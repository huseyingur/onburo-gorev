'use client';
/* Bilgilendirme modülü: admin / süpervizör yazar, herkes kendi adına "Okudum, Anladım" ile onaylar. */
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { fmtDT } from '../lib/util';
import { compressJpeg } from '../lib/image';
import { sysNotify } from './notify';
import { Modal, Menu, Field, Segmented, Msg, Loading, LoadError, Empty, toast, ask, errText, useModalClean } from './ui';

const BUCKET = 'bilgilendirme-ekleri';
const SELECT = '*, announcement_reads(user_id,version,read_at), announcement_files(id,path,name,mime,size,created_at)';
const MAX_FILES = 3;
const MAX_SIZE = 5 * 1024 * 1024;
const TYPES = ['image/jpeg', 'image/png', 'application/pdf'];

const myRead = (a, uid) => (a.announcement_reads || []).find(r => r.user_id === uid && r.version === a.version);
const needsMe = (a, uid) => !a.archived_at && a.created_by !== uid && !myRead(a, uid);
const filesOf = a => [...(a.announcement_files || [])].sort((x, y) => x.created_at.localeCompare(y.created_at));
const urgentFirst = (a, b) => (b.priority === 'acil') - (a.priority === 'acil') || b.created_at.localeCompare(a.created_at);

/* Güncel bilgilendirmeler + onay durumu + hatırlatmalar. Uygulama kabuğunda bir kez çağrılır.
   Hatırlatma: açılışta, yeni bilgilendirme gelince ve onaylanana kadar her saat başı (uygulama açıkken). */
export function useAnnouncements(uid, ver) {
  const [state, setState] = useState({ uid: null, list: [], error: null });
  const [local, setLocal] = useState(0);
  const reload = useCallback(() => setLocal(v => v + 1), []);

  useEffect(() => {
    if (!uid) return;
    let live = true;
    supabase.from('announcements').select(SELECT).is('archived_at', null).order('created_at', { ascending: false }).limit(200)
      .then(({ data, error }) => {
        if (!live) return;
        setState(s => (error ? { uid, list: s.uid === uid ? s.list : [], error } : { uid, list: data || [], error: null }));
      });
    return () => { live = false; };
  }, [uid, ver, local]);

  useEffect(() => {
    if (!uid) return;
    let timer;
    const kick = () => { clearTimeout(timer); timer = setTimeout(reload, 800); };
    const ch = supabase.channel('live-announcements');
    for (const table of ['announcements', 'announcement_reads', 'announcement_files']) ch.on('postgres_changes', { event: '*', schema: 'public', table }, kick);
    ch.subscribe();
    return () => { clearTimeout(timer); supabase.removeChannel(ch); };
  }, [uid, reload]);

  const ready = !!uid && state.uid === uid;
  const list = ready ? state.list : [];
  const pending = list.filter(a => needsMe(a, uid)).sort(urgentFirst);

  const pendingRef = useRef(pending); useLayoutEffect(() => { pendingRef.current = pending; });
  const remind = useCallback(() => {
    const p = pendingRef.current;
    if (!p.length) return;
    const urgent = p.some(a => a.priority === 'acil');
    sysNotify(urgent ? 'Acil duyuru onayınızı bekliyor' : 'Duyuruları kontrol ediniz',
      p.length === 1 ? p[0].title : `Onay bekleyen ${p.length} duyuru var`, 'bilgilendirme', 'bilgi');
  }, []);

  // Yeni (veya yeniden onaya açılan) bilgilendirme
  const known = useRef({ uid: null, keys: new Set() });
  const keys = pending.map(a => `${a.id}:${a.version}`).join(',');
  useEffect(() => {
    if (!ready) return;
    if (known.current.uid !== uid) known.current = { uid, keys: new Set() };
    const fresh = keys.split(',').filter(k => k && !known.current.keys.has(k));
    fresh.forEach(k => known.current.keys.add(k));
    if (fresh.length) remind();
  }, [ready, uid, keys, remind]);

  // Her saat başı (Kıbrıs saati tam saat farkı olduğu için UTC saat başıyla aynıdır)
  useEffect(() => {
    if (!uid) return;
    let hour = Math.floor(Date.now() / 3600e3);
    const t = setInterval(() => {
      const h = Math.floor(Date.now() / 3600e3);
      if (h !== hour) { hour = h; remind(); }
    }, 20e3);
    return () => clearInterval(t);
  }, [uid, remind]);

  const confirm = async a => {
    const { error } = await supabase.from('announcement_reads').insert({ announcement_id: a.id, version: a.version });
    if (error && error.code !== '23505') { // 23505: başka sekmede zaten onaylanmış
      toast(error.code === '42501' ? 'Duyuru değiştirilmiş veya arşivlenmiş. Güncel halini okuyup tekrar onaylayın.' : 'Onaylanamadı: ' + errText(error), { error: true });
      reload();
      return false;
    }
    const read = { user_id: uid, version: a.version, read_at: new Date().toISOString() };
    setState(s => ({ ...s, list: s.list.map(x => (x.id === a.id ? { ...x, announcement_reads: [...x.announcement_reads, read] } : x)) }));
    toast('Onayınız kaydedildi.');
    return true;
  };

  return { list, pending, loading: !ready, error: ready ? state.error : null, reload, confirm, local };
}

/* Ekler: depo özeldir, bir saat geçerli bağlantı üretilir */
function Files({ files, ver }) {
  const [urls, setUrls] = useState({});
  const paths = files.map(f => f.path).join('|');
  useEffect(() => {
    if (!paths) return;
    let live = true;
    supabase.storage.from(BUCKET).createSignedUrls(paths.split('|'), 3600).then(({ data }) => {
      if (live && data) setUrls(Object.fromEntries(data.filter(x => x.signedUrl).map(x => [x.path, x.signedUrl])));
    });
    return () => { live = false; };
  }, [paths, ver]);
  if (!files.length) return null;
  return (
    <ul className="files">
      {files.map(f => (
        <li key={f.id}>
          {urls[f.path] ? <a href={urls[f.path]} target="_blank" rel="noopener noreferrer">{f.name}</a> : <span>{f.name}</span>}
          <span className="meta"> · {f.mime === 'application/pdf' ? 'PDF' : 'Görsel'}</span>
        </li>
      ))}
    </ul>
  );
}

function ConfirmButton({ a, onConfirm }) {
  const [busy, setBusy] = useState(false);
  return (
    <button type="button" className="btn" disabled={busy} onClick={async () => { setBusy(true); await onConfirm(a); setBusy(false); }}>
      {busy ? 'Kaydediliyor…' : 'Okudum, Anladım'}
    </button>
  );
}

const byline = (a, c) => `${c.names[a.created_by] || '—'} · ${fmtDT(a.created_at)}${a.updated_at ? ` · güncellendi ${fmtDT(a.updated_at)}` : ''}`;

/* Yönetim için: kim okudu, kim okumadı */
function Readers({ a, c }) {
  const audience = c.people.filter(p => p.active && p.id !== a.created_by);
  const when = Object.fromEntries((a.announcement_reads || []).filter(r => r.version === a.version).map(r => [r.user_id, r.read_at]));
  const yes = audience.filter(p => when[p.id]); const no = audience.filter(p => !when[p.id]);
  return (
    <details className="readers">
      <summary>Okuyan {yes.length}/{audience.length}</summary>
      {no.length > 0 && <><h3>Okumayan ({no.length})</h3><ul>{no.map(p => <li key={p.id}>{c.names[p.id]}</li>)}</ul></>}
      {yes.length > 0 && <><h3>Okuyan ({yes.length})</h3><ul>{yes.map(p => <li key={p.id}>{c.names[p.id]} <span className="meta">· {fmtDT(when[p.id])}</span></li>)}</ul></>}
    </details>
  );
}

function Card({ a, c, onConfirm, onEdit, onArchive }) {
  const waiting = needsMe(a, c.me.id);
  const read = myRead(a, c.me.id);
  const own = c.isAdmin || a.created_by === c.me.id;
  const canEdit = own && c.can('bilgilendirmeler', 'edit');
  const canDel = own && c.can('bilgilendirmeler', 'delete');
  return (
    <article className={`card ann ${waiting ? 'is-waiting' : ''} ${a.priority === 'acil' ? 'is-urgent' : ''}`}>
      <div className="ann-head">
        <div>
          <h2>{a.title}{a.priority === 'acil' && <span className="badge is-urgent">Acil</span>}</h2>
          <div className="meta">{byline(a, c)}</div>
        </div>
        {(canEdit || canDel) && <Menu label={`İşlemler: ${a.title}`} items={[
          canEdit && !a.archived_at && { label: 'Düzenle', onClick: () => onEdit(a) },
          canDel && { label: a.archived_at ? 'Arşivden çıkar' : 'Arşive al', onClick: () => onArchive(a) },
        ]} />}
      </div>
      <div className="pre">{a.body}</div>
      <Files files={filesOf(a)} ver={c.ver} />
      {(waiting || read) && (
        <div className="actions">
          {waiting ? <ConfirmButton a={a} onConfirm={onConfirm} /> : <span className="badge is-ok">✓ Onayladınız · {fmtDT(read.read_at)}</span>}
        </div>
      )}
      {c.isMgr && <Readers a={a} c={c} />}
    </article>
  );
}

/* Büyük telefon fotoğrafları küçültülür; PDF olduğu gibi yüklenir */
async function prepare(file) {
  if (!TYPES.includes(file.type)) throw new Error(`${file.name}: yalnızca JPG, PNG veya PDF eklenebilir.`);
  let blob = file; let name = file.name;
  if (file.type !== 'application/pdf' && file.size > 1.8 * 1024 * 1024) { blob = await compressJpeg(file, 2200); name = name.replace(/\.\w+$/, '') + '.jpg'; }
  if (blob.size > MAX_SIZE) throw new Error(`${file.name}: dosya 5 MB'tan büyük.`);
  if (!blob.size) throw new Error(`${file.name}: dosya boş.`);
  return { blob, name: name.slice(-200), mime: blob.type };
}

/* Önce tüm dosyalar yüklenir; biri başarısız olursa kayıtlarda hiçbir şey değişmez.
   Sonra kaldırılanlar silinir ve yeniler tek işlemde kaydedilir. */
async function saveFiles(id, items, removed = []) {
  const bucket = supabase.storage.from(BUCKET);
  const rows = [];
  try {
    for (const f of items) {
      const ext = { 'image/jpeg': 'jpg', 'image/png': 'png', 'application/pdf': 'pdf' }[f.mime];
      const path = `${id}/${crypto.randomUUID()}.${ext}`;
      const up = await bucket.upload(path, f.blob, { contentType: f.mime });
      if (up.error) throw up.error;
      rows.push({ announcement_id: id, path, name: f.name, mime: f.mime, size: f.blob.size });
    }
    if (removed.length) {
      const del = await supabase.from('announcement_files').delete().in('id', removed.map(f => f.id));
      if (del.error) throw del.error;
    }
    if (rows.length) {
      const ins = await supabase.from('announcement_files').insert(rows);
      if (ins.error) {
        // Yeni kayıt yazılamadı: kaldırılan ekleri geri koy
        if (removed.length) await supabase.from('announcement_files').insert(removed.map(f => ({ announcement_id: id, path: f.path, name: f.name, mime: f.mime, size: f.size })));
        throw ins.error;
      }
    }
  } catch (x) {
    if (rows.length) await bucket.remove(rows.map(r => r.path));
    throw x;
  }
  if (removed.length) await bucket.remove(removed.map(f => f.path));
}

const CHANGED = 'Bu duyuru siz düzenlerken değiştirildi. Pencereyi kapatıp tekrar "Düzenle" deyin.';

function AnnouncementForm({ initial, onCancel, onSaved }) {
  const [title, setTitle] = useState(initial?.title || '');
  const [body, setBody] = useState(initial?.body || '');
  const [priority, setPriority] = useState(initial?.priority || 'normal');
  const [old, setOld] = useState(() => (initial ? filesOf(initial) : []));
  const [removed, setRemoved] = useState([]);
  const [picked, setPicked] = useState([]);
  const [reconfirm, setReconfirm] = useState(false);
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const clean = useModalClean();
  const room = MAX_FILES - old.length;

  const save = async e => {
    e.preventDefault(); setMsg('');
    if (!title.trim() || !body.trim()) { setMsg('Başlık ve açıklama yazın.'); return; }
    if (picked.length > room) { setMsg(`En fazla ${MAX_FILES} dosya eklenebilir.`); return; }
    setBusy(true);
    const fields = { title: title.trim(), body: body.trim(), priority };
    let created = null; let filesSaved = false;
    try {
      const ready = [];
      for (const f of picked) ready.push(await prepare(f)); // dosya hatası kayıttan önce görülsün
      if (!initial) {
        const { data, error } = await supabase.from('announcements').insert(fields).select('id').single();
        if (error) throw error;
        created = data.id;
        await saveFiles(created, ready);
      } else {
        // Eski formdan kaydedip başkasının değişikliğini veya yeniden onay isteğini ezmemek için
        const now = await supabase.from('announcements').select('version,updated_at').eq('id', initial.id).single();
        if (now.error) throw now.error;
        if (now.data.version !== initial.version || (now.data.updated_at || null) !== (initial.updated_at || null)) throw new Error(CHANGED);
        const filesChange = ready.length > 0 || removed.length > 0;
        if (filesChange) { await saveFiles(initial.id, ready, removed); filesSaved = true; }
        // Metin ve sürüm en son: yeniden onay istendiğinde ekler hazır olur.
        // updated_at gönderilmesi "güncellendi" damgasını ister (saati veritabanı yazar).
        let q = supabase.from('announcements')
          .update({ ...fields, ...(reconfirm ? { version: initial.version + 1 } : {}), ...(filesChange ? { updated_at: new Date().toISOString() } : {}) })
          .eq('id', initial.id).eq('version', initial.version);
        q = initial.updated_at ? q.eq('updated_at', initial.updated_at) : q.is('updated_at', null);
        const { data, error } = await q.select('id');
        if (error) throw error;
        if (!data?.length) throw new Error(CHANGED);
      }
      clean(); toast(initial ? 'Duyuru güncellendi.' : 'Duyuru yayınlandı.'); onSaved();
    } catch (x) {
      if (created) { // yayınlandı ama ek yüklenemedi: formu açık bırakmak ikinci kopya oluşturur
        clean(); toast('Duyuru yayınlandı ancak ek yüklenemedi. "Düzenle" ile tekrar ekleyin. ' + errText(x), { error: true }); onSaved();
      } else if (filesSaved) { // ekler değişti ama metin kaydedilemedi: aynı formla tekrar denemek ekleri çoğaltır
        clean(); toast('Ekler değişti ancak metin kaydedilemedi. "Düzenle" ile kontrol edin. ' + errText(x), { error: true }); onSaved();
      } else { setMsg('Kaydedilemedi: ' + errText(x)); setBusy(false); }
    }
  };

  return (
    <form onSubmit={save}>
      <Field label="Başlık" required><input value={title} onChange={e => setTitle(e.target.value)} maxLength={200} placeholder="Örn. Kahvaltı saati değişti" data-autofocus /></Field>
      <Field label="Açıklama" required><textarea value={body} onChange={e => setBody(e.target.value)} maxLength={5000} rows={6} /></Field>
      <div className="field">
        <span className="label">Önem</span>
        <Segmented label="Önem" value={priority} onChange={setPriority} options={[['normal', 'Normal'], ['acil', 'Acil']]} />
        {priority === 'acil' && <div className="hint">Onaylanana kadar uygulama açılışında pencere olarak gösterilir.</div>}
      </div>
      {old.length > 0 && (
        <ul className="files">
          {old.map(f => <li key={f.id}>{f.name} <button type="button" className="linkbtn inl" onClick={() => { setOld(old.filter(x => x.id !== f.id)); setRemoved([...removed, f]); }}>Kaldır</button></li>)}
        </ul>
      )}
      {room > 0 && (
        <Field label="Dosya ekle" optional hint={`JPG, PNG veya PDF · en fazla ${room} dosya · her biri 5 MB`}>
          <input type="file" multiple accept={TYPES.join(',')} onChange={e => setPicked([...e.target.files])} />
        </Field>
      )}
      {initial && (
        <label className="toggle"><input type="checkbox" checked={reconfirm} onChange={e => setReconfirm(e.target.checked)} />Tekrar onay iste (herkes yeniden onaylar)</label>
      )}
      <Msg>{msg}</Msg>
      <div className="actions">
        <button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : initial ? 'Kaydet' : 'Yayınla'}</button>
        <button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button>
      </div>
    </form>
  );
}

export function AnnouncementsScreen({ c, ann, Head }) {
  const [tab, setTab] = useState('current');
  const [editing, setEditing] = useState(null); // null | 'new' | kayıt
  const [archive, setArchive] = useState({ list: null, error: null });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (tab !== 'archive') return;
    let live = true;
    supabase.from('announcements').select(SELECT).not('archived_at', 'is', null).order('archived_at', { ascending: false }).limit(100)
      .then(({ data, error }) => { if (live) setArchive(s => ({ list: error ? s.list : data, error })); });
    return () => { live = false; };
  }, [tab, c.ver, ann.local, attempt]);

  const toggleArchive = async a => {
    const back = !!a.archived_at;
    if (!back && !(await ask({ title: 'Arşive alınsın mı?', body: `"${a.title}" için onay istenmez ve hatırlatma gönderilmez. Onay kayıtları saklanır.`, confirm: 'Arşive al' }))) return;
    const { data, error } = await supabase.from('announcements').update({ archived_at: back ? null : new Date().toISOString() }).eq('id', a.id).select('id');
    if (error || !data?.length) { toast('Kaydedilemedi: ' + (error ? errText(error) : 'yetkiniz yok.'), { error: true }); return; }
    toast(back ? 'Arşivden çıkarıldı.' : 'Arşive alındı.');
    setArchive({ list: null, error: null }); ann.reload();
  };

  const card = a => <Card key={a.id} a={a} c={c} onConfirm={ann.confirm} onEdit={setEditing} onArchive={toggleArchive} />;
  const others = ann.list.filter(a => !needsMe(a, c.me.id));

  return (<>
    <Head page="bilgi" sub={ann.loading ? undefined : ann.pending.length ? `${ann.pending.length} duyuru onayınızı bekliyor` : 'Onay bekleyen duyurunuz yok'}>
      {c.can('bilgilendirmeler', 'add') && <button type="button" className="btn" onClick={() => setEditing('new')}>Yeni duyuru</button>}
    </Head>
    <div className="tabs"><Segmented label="Görünüm" value={tab} onChange={setTab} options={[['current', 'Güncel'], ['archive', 'Arşiv']]} /></div>
    {tab === 'current' && (<>
      {ann.loading && <Loading rows={3} />}
      {ann.error && <LoadError error={ann.error} onRetry={ann.reload} />}
      {!ann.loading && !ann.error && !ann.list.length && <Empty title="Henüz duyuru yok" />}
      {ann.pending.length > 0 && <section><h2>Onay bekleyenler <span className="count-quiet">{ann.pending.length}</span></h2>{ann.pending.map(card)}</section>}
      {others.length > 0 && <section>{ann.pending.length > 0 && <h2>Diğer duyurular</h2>}{others.map(card)}</section>}
    </>)}
    {tab === 'archive' && (<>
      {archive.error && <LoadError error={archive.error} onRetry={() => setAttempt(attempt + 1)} />}
      {!archive.list && !archive.error && <Loading rows={3} />}
      {archive.list && !archive.list.length && <Empty title="Arşiv boş" />}
      {(archive.list || []).map(card)}
    </>)}
    {editing && (
      <Modal title={editing === 'new' ? 'Yeni duyuru' : 'Duyuruyu düzenle'} onClose={() => setEditing(null)}>
        <AnnouncementForm initial={editing === 'new' ? null : editing} onCancel={() => setEditing(null)} onSaved={() => { setEditing(null); ann.reload(); }} />
      </Modal>
    )}
  </>);
}

/* Acil ve onaylanmamış bilgilendirme: uygulama açılışında (ve yeni geldiğinde) pencere olarak */
export function UrgentPopup({ c, ann }) {
  const [later, setLater] = useState(() => new Set());
  const queue = ann.pending.filter(a => a.priority === 'acil' && !later.has(`${a.id}:${a.version}`));
  const a = queue[0];
  const key = a ? `${a.id}:${a.version}` : '';
  const [shown, setShown] = useState('');
  // Başka bir pencere / form açıkken üstüne açılmaz; kapanınca gösterilir
  useEffect(() => {
    if (!key || shown === key) return;
    const tryShow = () => { if (!document.querySelector('.modal:not(.urgent-popup .modal)')) setShown(key); };
    tryShow();
    const t = setInterval(tryShow, 2000);
    return () => clearInterval(t);
  }, [key, shown]);
  if (!a || shown !== key) return null;
  const close = () => setLater(s => new Set(s).add(key));
  return (<div className="urgent-popup">
    <Modal key={key} title={a.title} subtitle={`Acil duyuru · ${byline(a, c)}`} onClose={close}>
      <div className="pre">{a.body}</div>
      <Files files={filesOf(a)} ver={c.ver} />
      <div className="actions">
        <ConfirmButton a={a} onConfirm={ann.confirm} />
        <button type="button" className="btn ghost" onClick={close}>Daha sonra</button>
        {queue.length > 1 && <span className="meta push">{queue.length - 1} acil duyuru daha var</span>}
      </div>
    </Modal>
  </div>);
}
