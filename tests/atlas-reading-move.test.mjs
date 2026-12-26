import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';import vm from 'node:vm';
const html=readFileSync(new URL('../index.html',import.meta.url),'utf8'),start=html.indexOf('async function saveNewReadingCard(){'),end=html.indexOf('window.atlasBootReady?.();startAtlas();',start);assert.ok(start>0&&end>start);
const fn=html.slice(start,end);
const fixture=({failure=false,pending=0,foreign=false,duplicate=false,missing=false,newBook=false}={})=>{
const fields={title:{value:'Synthetic'},author:{value:'Example'},startedOn:{value:'26.12.2026'},rating:{value:'8'},bookNonfiction:{checked:false},cities:{value:'City'},period:{value:'Period'},notes:{value:'Original'},saveBookButton:{disabled:false}};
let errors=[],calls=[],events=[];
const c={ready:true,account:{id:'user'},bookSaving:false,pending,failed:[],editing:newBook?null:'old',picked:['USA'],draftCover:missing?'':'https://example.test/cover.jpg',knownBooks:new Map([['old',{path:missing?'user/covers/test.jpg':null}]]),scheduledBooks:new Map([['old','record']]),books:[{id:'old',title:'Synthetic'}],planRows:[],planImages:new Map(),planSeq:0,planBusy:false,planOwner:'user',
$:id=>fields[id],parseReadDate:()=>({date:'2026-12-26'}),bookError:e=>errors.push(e),canonicalReadingPlans:async()=>duplicate?[{id:'plan'}]:[],matchingReadingPlan:rows=>rows[0],sameReadingBook:()=>false,confirm:()=>true,validCoverLink:s=>s,crypto:{randomUUID:()=> 'plan'},
db:{rpc:async(name,args)=>{calls.push({name,args});if(foreign)c.account={id:'other'};if(failure)return {error:new Error('failed')};return {data:{id:'plan',plan:{id:'plan',status:'reading',has_custom_cover:false,post_ids:['p1','p2']}}}},from:()=>{throw Error('Direct delete forbidden')}},
render:()=>events.push('render'),readingEditorMode:()=>{},switchView:()=>events.push('switch'),plansPaint:()=>{},plansRefresh:()=>{},circleSchedule:()=>events.push('circle'),toast:()=>events.push('toast')};
vm.createContext(c);vm.runInContext(fn,c);return {c,errors,calls,events,fields}};
for(const options of [{},{failure:true},{pending:1},{foreign:true},{duplicate:true},{missing:true},{newBook:true}]){
 const {c,errors,calls,events,fields}=fixture(options);await c.saveNewReadingCard();
 assert.equal(fields.saveBookButton.disabled,false);assert.equal(c.bookSaving,false);assert.equal(c.pending,options.pending||0);
 if(options.pending||options.missing){assert.equal(calls.length,0);assert.equal(c.books.length,1);assert.equal(errors.length,1)}else{
 assert.equal(calls.length,1);assert.equal(calls[0].name,'atlas_save_reading_card_atomic');assert.equal(calls[0].args.p_original_id,options.newBook?null:'old');assert.equal(calls[0].args.p_details.startedOn,'2026-12-26');assert.equal(calls[0].args.p_details.notes,'Original');
 if(options.foreign||options.failure){assert.equal(c.books.length,1);assert.equal(c.knownBooks.has('old'),true);assert.equal(c.planRows.length,0);assert.equal(events.length,0)}else{assert.equal(c.books.length,options.newBook?1:0);assert.equal(c.planRows[0].status,'reading');assert.equal(c.planRows[0].post_ids.length,2);assert.ok(events.includes('circle'));assert.ok(events.includes('toast'))}
 }
 console.log('PASS client '+JSON.stringify(options));
}
