import { TZ } from './util.js';
// Vardiya bitimine yakın saatler (Kıbrıs): 14–17, 22–01, 06–09
export function closingSoon(now = new Date()) {
  const h = Number(now.toLocaleTimeString('en-GB', { timeZone: TZ, hour: '2-digit', hourCycle: 'h23' }).slice(0, 2));
  return (h >= 14 && h < 17) || h >= 22 || h < 1 || (h >= 6 && h < 9);
}
