// Run with node test_ui.js. No browser or external services required.
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
function element() {
  return {
    value: "",
    textContent: "",
    innerHTML: "",
    dataset: {},
    hidden: false,
    scrollTop: 0,
    handlers: {},
    addEventListener(name, fn) {
      this.handlers[name] = fn;
    },
    querySelectorAll() {
      return [];
    },
    contains() {
      return false;
    },
    setAttribute(name, value) {
      this[name] = value;
    },
    removeAttribute(name) {
      delete this[name];
    },
  };
}
const elements = new Map();
const get = (id) => {
  if (!elements.has(id)) elements.set(id, element());
  return elements.get(id);
};
get("initial-runs").textContent = JSON.stringify({
  runs: [],
  transfers: [],
  error: null,
});
get("ui-templates").textContent = JSON.stringify(Object.fromEntries(
  fs.readdirSync("templates/client").filter(name => name.endsWith(".html"))
    .map(name => [name.slice(0, -5), fs.readFileSync("templates/client/" + name, "utf8").trim()]),
));
get("import-form").elements = { url: element() };
get("import-form").querySelector = () => get("submit");
get("transfer-sort").value = "status";
get("transfer-page-size").value = "50";
const panels = ["start", "transfers", "files"].map((view) => ({
  ...element(),
  dataset: { view },
}));
const links = panels.map((panel) => ({
  ...element(),
  hash: "#" + panel.dataset.view,
}));
const context = vm.createContext({
  URL,
  console,
  location: { hash: "#start" },
  window: { addEventListener() {} },
  document: {
    getElementById: get,
    querySelectorAll: (s) =>
      s === "[data-view]" ? panels : s === ".nav a" ? links : [],
    addEventListener() {},
  },
  EventSource: class {
    close() {}
  },
  Date,
  Map,
  Set,
});
vm.runInContext(fs.readFileSync("ui.js", "utf8"), context);
const run = (code) => vm.runInContext(code, context);
assert.equal(panels[0].hidden, false);
assert.equal(panels[1].hidden, true);
run("location.hash='#files';route()");
assert.equal(panels[2].hidden, false);
assert.equal(links[2]["aria-current"], "page");
assert.equal(context.document.title, "Bibliotheek · Bandje");
run(
  `snapshot={error:null,runs:[{id:'123',submissionId:'run',name:'<script>bad</script>',phase:'progress',total:2,counts:{completed:1,downloading:1},tracks:[{batchId:'batch',title:'Song <one>',artist:'Artist',status:'downloading',source:'Peer',percent:50}]}],transfers:[{id:'file',batchId:'batch',name:'Song <one>',username:'Peer',folder:'Music',kind:'downloading',state:'InProgress',percent:50,size:1000,done:500,speed:100,date:'',order:0}]};renderRuns();renderTransfers()`,
);
assert.ok(
  get("run-list").innerHTML.includes("&lt;script&gt;bad&lt;/script&gt;"),
);
assert.ok(get("run-list").innerHTML.includes("1 / 2"));
assert.ok(get("transfer-list").innerHTML.includes('aria-valuenow="50"'));
assert.ok(get("transfer-list").innerHTML.includes("Song &lt;one&gt;"));
assert.ok(!get("transfer-list").innerHTML.includes(">InProgress</span>"));
get("transfer-search").value = "missing";
get("transfer-search").handlers.input();
assert.ok(get("transfer-list").innerHTML.includes("Geen downloads gevonden"));
get("transfer-search").value = "";
run("snapshot.error='Source offline';renderTransfers()");
assert.equal(get("queue-notice").hidden, false);
run(
  "snapshot.error=null;snapshot.transfers=Array.from({length:153},(_,i)=>({...snapshot.transfers[0],id:String(i),name:'File '+String(i).padStart(3,'0')}));renderTransfers()",
);
assert.equal(
  (get("transfer-list").innerHTML.match(/class="download-row/g) || []).length,
  50,
);
assert.equal(get("transfer-results").textContent, "1–50 van 153 downloads");
assert.equal(get("transfer-previous").disabled, true);
get("transfer-next").handlers.click();
assert.equal(
  (get("transfer-list").innerHTML.match(/class="download-row/g) || []).length,
  50,
);
assert.equal(get("transfer-results").textContent, "51–100 van 153 downloads");
get("transfer-page").value = "4";
get("transfer-page").handlers.change();
assert.equal(get("transfer-results").textContent, "151–153 van 153 downloads");
assert.equal(get("transfer-next").disabled, true);
// Page is clamped when live updates shrink the result set.
run("snapshot.transfers=snapshot.transfers.slice(0,10);renderTransfers()");
assert.equal(get("transfer-results").textContent, "1–10 van 10 downloads");
get("transfer-search").value = "Artist Song";
get("transfer-search").handlers.input();
assert.equal(get("transfer-results").textContent, "1–10 van 10 downloads");
get("transfer-status").dataset.value = "completed";
run("renderTransfers()");
assert.equal(get("transfer-results").textContent, "0 downloads");
get("transfer-reset").handlers.click();
assert.equal(get("transfer-results").textContent, "1–10 van 10 downloads");
// Older imports retain metadata even when outside the eight recent runs.
run("snapshot.transfers.push({...snapshot.transfers[0],id:'old',batchId:'old-batch',importId:'old-import',importName:'Old playlist',title:'Old song',artist:'Older artist'});renderTransfers()");
get("transfer-import").value = "old-import";
get("transfer-import").handlers.change();
assert.equal(get("transfer-results").textContent, "1–1 van 1 downloads");
assert.ok(get("transfer-list").innerHTML.includes("Old song"));
get("transfer-reset").handlers.click();
// Status sorting is global, not overridden by import grouping.
run("snapshot.transfers[0].kind='completed';snapshot.transfers[10].kind='downloading';renderTransfers()");
assert.ok(get("transfer-list").innerHTML.indexOf("Old song") < get("transfer-list").innerHTML.indexOf("Klaar"));
for (const [kind, name] of [["track", "Track"], ["album", "Album"], ["playlist", "Playlist"]]) {
  run(`snapshot.runs[0].kind='${kind}';snapshot.runs[0].phase='resolving';snapshot.runs[0].tracks=[];renderRuns()`);
  assert.ok(get("run-list").innerHTML.includes(name + " uitlezen…"));
  assert.ok(get("run-list").innerHTML.includes("Je " + kind + " uitlezen"));
}
run("snapshot.library={html:'<div>Newly arrived file</div>',error:null};renderLibrary()");
assert.ok(get('library-list').innerHTML.includes('Newly arrived file'));
assert.ok(get('library-transfers').innerHTML.includes('aria-valuenow="50"'));
// Library is independent of Downloads filters and handles completion live.
get('transfer-search').value = 'does not match';
run("snapshot.transfers=snapshot.transfers.slice(0,1);snapshot.transfers[0].kind='completed';snapshot.transfers[0].percent=100;renderLibrary()");
assert.ok(get('library-transfers').innerHTML.includes('Klaar'));
run("snapshot.library={html:null,error:'Folder removed'};renderLibrary()");
assert.equal(get('library-list').innerHTML, '');
assert.equal(get('library-error').textContent, 'Folder removed');
assert.ok(run("sourceIcon('youtube')").includes('aria-label="Gedownload via YouTube"'));
assert.ok(run("sourceIcon('soulseek')").includes('alt="Gedownload via Soulseek"'));
assert.ok(!run("sourceIcon('')").includes('<img'));
console.log("UI checks passed");
