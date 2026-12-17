/* PMS oda tipi kodları (PMS "Oda Tipleri" raporu) ve voucher -> PMS eşleştirmesi. */
import { key, norm } from './text.js';
export const ROOMS = [['SFR','Superior French'],['SFRS','Superior French + Single'],['STW','Superior Twin'],['STRP','Superior Triple'],['CDK','Corner Deluxe'],['JSUITE','Junior Suite'],['GSUITE','Grand Suite'],['ESUITE','Emerald Suite'],['SSUITE','Sapphire Suite'],['HNCP','Handicapped'],['RS1+0','Residence Studio 1+0'],['RS1+1','Residence Deluxe 1+1'],['RS2+1','Residence Family 2+1'],['MLDV','Maldive'],['GLSUITE','Grand Luxury Suite']];
export const codeKey = s => norm(s).replace(/[^A-Z0-9+]/g, ''); // "+" korunur: HB+ ile HB farklıdır
export const boardKey = s => (codeKey(s) === 'AI' ? 'UHD' : codeKey(s)); // AI kullanılmıyor: UHD ile aynı
// Önce acenteye özel, yoksa tüm acentelere ('') ait satır
export const findRoomMap = (map, agency, room) => [agency, ''].map(a => map.find(m => m.acente === (a || '') && m.voucher_key === key(room))).find(Boolean);
