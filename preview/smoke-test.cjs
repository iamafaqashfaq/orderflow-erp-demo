// Local, dependency-free smoke test for preview behavior. This exercises
// the JavaScript handlers with a minimal DOM adapter; it is not a browser test.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const html = fs.readFileSync(path.join(__dirname, 'index.html'), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];
class FakeElement {
  constructor(){this.innerHTML='';this.textContent='';this.value='';this.listeners={};this.classList={add(){}};}
  addEventListener(t,f){this.listeners[t]=f;}
  emit(t,target=this){this.listeners[t]?.({target});}
  querySelector(){return new FakeElement();}
  focus(){}
  setAttribute(){}
  showModal(){}
  scrollIntoView(){}
}
const els = new Map();
const document={getElementById(id){if(!els.has(id))els.set(id,new FakeElement());return els.get(id);}};
vm.runInNewContext(script, {document, Date, Intl});
const $=document.getElementById;
const click = (id, data) => $(id).emit('click',{closest(){return {dataset:data}}});
const countRows = () => ( $('rows').innerHTML.match(/data-order=/g)||[] ).length;
assert.equal(countRows(),12);
assert.match($('metrics').innerHTML, /<strong>12<\/strong>/);
assert.match($('detailPanel').innerHTML, /OF-260101/);
$('query').value='Cedar'; $('query').emit('input');
assert.equal(countRows(),1);
click('rows',{order:'105'});
assert.match($('detailPanel').innerHTML,/OF-260105/);
assert.match($('detailPanel').innerHTML,/data-transition="Confirmed"/);
click('detailPanel',{transition:'Confirmed',version:'1'});
assert.match($('detailPanel').innerHTML,/Moved to Confirmed/);
assert.match($('detailPanel').innerHTML,/data-transition="InProduction"/);
click('detailPanel',{transition:'InProduction',version:'2'});
assert.doesNotMatch($('detailPanel').innerHTML,/data-transition="Cancelled"/);
$('query').value=''; $('query').emit('input');
$('statusFilter').value='InProduction';$('statusFilter').emit('change');
assert.equal(countRows(),4);
$('statusFilter').value='Draft';$('statusFilter').emit('change');
assert.equal(countRows(),1);
click('rows',{order:'111'});click('detailPanel',{transition:'Cancelled',version:'1'});
assert.match($('detailPanel').innerHTML,/Moved to Cancelled/);
assert.equal(countRows(),0);
$('resetDialog').returnValue='reset';$('resetDialog').emit('close');
assert.equal(countRows(),12);
assert.match($('detailPanel').innerHTML,/OF-260101/);
console.log('PASS: preview JavaScript initialization, search, selection, lifecycle transitions, cancellation restriction, status filters, cancellation and reset (DOM adapter, not browser).');
