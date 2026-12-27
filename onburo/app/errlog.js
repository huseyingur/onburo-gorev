'use client';
import { supabase } from '../lib/supabase';
import { createErrorLogger } from '../lib/errlog';

export const logError = createErrorLogger({
  send: row => supabase.from('app_errors').insert(row), // .select() yok: kaydı yalnızca Yönetici / Manager okuyabilir
  page: () => window.location.hash || '#',
});

/* React dışında kalan hatalar (olay işleyicileri, yakalanmamış söz reddi); döndürdüğü işlev dinleyicileri kaldırır */
export function watchErrors() {
  const onError = e => { logError(e.error); };
  const onReject = e => { logError(e.reason); };
  window.addEventListener('error', onError);
  window.addEventListener('unhandledrejection', onReject);
  return () => { window.removeEventListener('error', onError); window.removeEventListener('unhandledrejection', onReject); };
}
