const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname, '../menu/ai-swapper.js'), 'utf8');
// DOM plumbing only; use the production AiSetting/AiSlot/config adapters.
function element() {
  return {
    children: [], dataset: {}, classList: {add() {}, remove() {}, toggle() {}},
    appendChild(child) { this.children.push(child); return child; },
    replaceChildren() { this.children = []; }, setAttribute() {}, removeAttribute() {},
    addEventListener() {}, querySelector() { return element(); }, querySelectorAll() { return []; },
  };
}
function freeze(value) {
  if (value && typeof value === 'object') {
    Object.values(value).forEach(freeze);
    Object.freeze(value);
  }
  return value;
}
async function open(config) {
  const context = vm.createContext({
    SANDBOX_FUNCTIONS: {}, DONE_EVENT_NAME: 'ready', addEventListener() {}, Intl,
    document: {createElement: element},
    HOST_FUNCTIONS: {getCurrentConfig: async () => config},
  });
  vm.runInContext(source, context);
  vm.runInContext(`
    AI_SLOTS_NAMES.forEach(name => AI_SLOTS.set(name, new AiSlot(name)));
    FOUND_AI_META.set('ucp/plugins/test/resources/ai/Wolf/', {
      root:'ucp/plugins/test/resources/ai/Wolf/', name:'Wolf', defaultLang:'en', supportedLang:['en'],
      switched:{aic:true, aiv:true, startTroops:true},
    });
  `, context);
  await vm.runInContext('receiveCurrentConfig()', context);
  return context;
}
(async () => {
  const selection = {name:'Wolf', root:'ucp/plugins/test-1.0.0/resources/ai/Wolf/', active:true};
  const config = freeze({baseline:{}, user:{
    'ai.wolf.startTroops': {...selection, tunnelerCounts:{normal:3, deathmatch:0}},
    'ai.wolf.aic': selection,
    'ai.wolf.aiv': {...selection, active:false},
  }});
  const context = await open(config);
  const result = vm.runInContext('createResultConfig()', context);
  assert.equal(result['ai.wolf.startTroops'].tunnelerCounts.normal, 3);
  assert.equal(result['ai.wolf.startTroops'].tunnelerCounts.deathmatch, 0);
  assert.equal(result['ai.wolf.aic'].active, true);
  assert.equal(result['ai.wolf.aiv'].active, false);
  assert.equal(result.menu.wolf.length, 1);
  // Reopening the real output restores the menu layout and all resource values.
  const reopened = await open(freeze({baseline:{}, user:JSON.parse(JSON.stringify(result))}));
  assert.equal(JSON.stringify(vm.runInContext('createResultConfig()', reopened)), JSON.stringify(result));
  vm.runInContext("AI_SLOTS.get('wolf').customizeTunnelerCount('normal', 7)", reopened);
  assert.equal(vm.runInContext("createResultConfig()['ai.wolf.startTroops'].tunnelerCounts.normal", reopened), 7);
  assert.equal(config.user['ai.wolf.startTroops'].tunnelerCounts.normal, 3);

  const required = await open(freeze({baseline:{'ai.wolf.startTroops': {modifications:{value:{
    qualifier:'required', entity:'Test pack', content:{...selection,tunnelerCounts:{normal:1}},
  }}}}, user:config.user}));
  vm.runInContext("AI_SLOTS.get('wolf').customizeTunnelerCount('normal', 99)", required);
  assert.equal(vm.runInContext("AI_SLOTS.get('wolf').getEffectiveSetting('startTroops').tunnelerCounts.normal", required), 1);
  assert.equal(vm.runInContext("createResultConfig()['ai.wolf.startTroops']", required), undefined);
  console.log('PASS: imported resource selections, immutable host input, native count overrides, menu round trip and required baseline precedence.');
})().catch(error => { console.error(error); process.exitCode = 1; });
