/* PMS oda tipi kodları (PMS "Oda Tipleri" raporu) ve voucher -> PMS eşleştirmesi. */
import { key, norm } from './text.js';
export const ROOMS = [['SFR','Superior French'],['SFRS','Superior French + Single'],['STW','Superior Twin'],['STRP','Superior Triple'],['CDK','Corner Deluxe'],['JSUITE','Junior Suite'],['GSUITE','Grand Suite'],['ESUITE','Emerald Suite'],['SSUITE','Sapphire Suite'],['HNCP','Handicapped'],['RS1+0','Residence Studio 1+0'],['RS1+1','Residence Deluxe 1+1'],['RS2+1','Residence Family 2+1'],['MLDV','Maldive'],['GLSUITE','Grand Luxury Suite']];
// PMS raporlarının "Oda Tipi" sütunu kod (SFR) veya tam ad (SUPERIOR TWIN ROOM) olabilir
const ROOM_NAMES = { SFR: 'SUPERIOR FRENCH ROOM', SFRS: 'SUPERIOR FRENCH + SINGLE ROOM', STW: 'SUPERIOR TWIN ROOM', STRP: 'SUPERIOR TRIPLE ROOM', CDK: 'CORNER DELUXE ROOM', JSUITE: 'JUNIOR SUITE', GSUITE: 'GRAND SUITE', ESUITE: 'EMERALD SUITE', SSUITE: 'SAPPHIRE SUITE', HNCP: 'HANDICAPPED ROOM', 'RS1+0': 'RESIDENCE STUDIO (1+0)', 'RS1+1': 'RESIDENCE DELUXE (1+1)', 'RS2+1': 'RESIDENCE FAMILY (2+1)', MLDV: 'MALDIVE', GLSUITE: 'GRAND LUXURY SUITE' };
export const codeKey = s => norm(s).replace(/[^A-Z0-9+]/g, ''); // "+" korunur: HB+ ile HB farklıdır
const NAME_TO_CODE = new Map(Object.entries(ROOM_NAMES).map(([c, n]) => [codeKey(n), codeKey(c)]));
export const roomCode = s => NAME_TO_CODE.get(codeKey(s)) || codeKey(s); // ad verilmişse koda çevirir
export const boardKey = s => (codeKey(s) === 'AI' ? 'UHD' : codeKey(s)); // AI kullanılmıyor: UHD ile aynı
// Önce acenteye özel, yoksa tüm acentelere ('') ait satır
export const findRoomMap = (map, agency, room) => [agency, ''].map(a => map.find(m => m.acente === (a || '') && m.voucher_key === key(room))).find(Boolean);
