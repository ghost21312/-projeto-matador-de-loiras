const fs = require('fs'), vm = require('vm');
const src = fs.readFileSync(process.argv[2], 'utf8').split('\n');
function grab(start, end) { // linhas do literal "var x_default = {...};"
  const text = src.slice(start, end).join('\n');
  const body = text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1);
  return vm.runInNewContext('(' + body + ')', {}, { timeout: 2000 });
}
const lines = src.map((l, i) => [l, i]);
const at = name => lines.find(([l]) => l.startsWith('var ' + name + ' = {'))[1];
const foods = grab(at('foods_default'), at('household_default') - 1);
const household = grab(at('household_default'), at('profiles_default') - 1);
const num = v => (v && typeof v === 'object') ? 0 : (v ?? null);
const byId = {};
for (const h of household.foods) byId[h.taco_id] = h.measures.map(m => ({ n: m.measure, g: m.grams }));
const out = foods.foods.map(f => ({
  id: f.id, n: f.name, c: f.category,
  k: num(f.nutrients.energy_kcal), p: num(f.nutrients.protein_g), cb: num(f.nutrients.carbohydrate_g),
  f: num(f.nutrients.lipids_g), fb: num(f.nutrients.dietary_fiber_g),
  m: byId[f.id] || []
}));
fs.writeFileSync(process.argv[3], JSON.stringify(out));
console.log(out.length, 'alimentos;', out.filter(x => x.m.length).length, 'com medidas caseiras');
console.log(JSON.stringify(out[0]));
