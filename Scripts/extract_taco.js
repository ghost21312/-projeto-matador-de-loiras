// Gera App/Foods.json a partir do pacote npm taco-br-mcp (MIT), que embute:
// TACO 4ª ed. (NEPA/UNICAMP, 2011) — reprodução permitida citando a fonte — e
// medidas caseiras do IBGE (POF 2008-2009, Tabela de Medidas Referidas).
// Uso: node Scripts/extract_taco.js caminho/para/taco-br-mcp/dist/server.js App/Foods.json
const fs = require('fs'), vm = require('vm');
const src = fs.readFileSync(process.argv[2], 'utf8');
/// Recorta o objeto literal que começa em "var <nome> = {", contando chaves fora de strings.
function literal(name) {
  const start = src.indexOf('{', src.indexOf('var ' + name + ' = {'));
  let depth = 0, quote = null;
  for (let i = start; i < src.length; i++) {
    const c = src[i];
    if (quote) { if (c === '\\') i++; else if (c === quote) quote = null; continue; }
    if (c === '"' || c === "'" || c === '`') quote = c;
    else if (c === '{') depth++;
    else if (c === '}' && --depth === 0) return vm.runInNewContext('(' + src.slice(start, i + 1) + ')', {}, { timeout: 3000 });
  }
  throw new Error('literal não encerrado: ' + name);
}
const foods = literal('foods_default'), household = literal('household_default');
const num = v => (v && typeof v === 'object') ? 0 : (v ?? null);   // "Tr" (traço) vira 0
const measures = {};
for (const h of household.foods) measures[h.taco_id] = h.measures.map(m => ({ n: m.measure, g: m.grams }));
const out = foods.foods.map(f => ({
  id: f.id, n: f.name, c: f.category,
  k: num(f.nutrients.energy_kcal), p: num(f.nutrients.protein_g), cb: num(f.nutrients.carbohydrate_g),
  f: num(f.nutrients.lipids_g), fb: num(f.nutrients.dietary_fiber_g),
  m: measures[f.id] || []
}));
fs.writeFileSync(process.argv[3], JSON.stringify(out));
console.log(out.length, 'alimentos;', out.filter(x => x.m.length).length, 'com medidas caseiras');
