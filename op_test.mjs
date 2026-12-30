import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const q = async (s) => db.exec(s);
const cases = [
  'create operator public.% (text, text) with function public.__sim(text,text)',
  'create operator public.% (text, text) as (2) returns boolean with function public.__sim(text,text)',
  'create operator public.% (text, text) is commutative with function public.__sim(text,text)',
];
try {
  await q('create schema if not exists public');
  await q('create or replace function public.__sim(text,text) returns real language sql immutable stable as $$ select 0.5 $$');
  console.log('func ok');
  for (const c of cases) {
    try { await q(c); console.log('OK:', c); }
    catch (e) { console.log('ERR:', e.message); }
  }
  try { await q(`select ('abc' % 'abd') as r`); console.log('usage ok'); }
  catch (e) { console.log('usage ERR', e.message); }
} finally { await db.close(); }