export const DAY = 86400000;
export const names = {
 app_opened:['App opened','Frontend','Usable fresh launch or a return after 30 minutes inactive.'],
 google_auth_clicked:['Google sign-in started','Frontend','Explicit tap; one auth_attempt_id per interactive attempt.'],
 auth_succeeded:['Authentication verified','Auth','Valid server-verified session. auth_mode separates interactive sign-in from restoration.'],
 auth_failed:['Authentication failed','Frontend / auth','Observable rejection, network failure or cancellation; fixed error codes only.'],
 navigation_clicked:['Navigation clicked','Frontend','Explicit tab-bar tap, including reselecting a tab. Redirects do not count.'],
 training_session_creation_started:['Training creation started','Frontend','Editor opened (attempt_stage=editor) or save submitted (attempt_stage=save).'],
 training_session_created:['Training session saved','Backend','A committed create_session receipt, deduplicated by saved record ID.'],
 training_session_creation_failed:['Training creation failed','Backend / frontend','Observed save response or local validation failure; failure_stage distinguishes them.'],
 quick_log_tapped:['Quick log tapped','Frontend','A user explicitly submits a quick log. Attempt ID is the new log UUID.'],
 quick_log_created:['Quick log saved','Backend','A committed create_quick_log receipt. Optimistic UI is never a saved event.'],
 quick_log_failed:['Quick log failed','Backend / frontend','Observable save failure, correlated by creation_attempt_id.'],
 onboarding_step_viewed:['Setup step viewed','Frontend','Profile setup, Roll call, widgets or stamps displayed.'],
 onboarding_step_completed:['Setup step completed','Frontend / backend','Profile is persisted, or a user finishes an optional introduction.']
};
const dateFormatters=new Map(),dayCache=new Map();
export function day(t, zone='America/Los_Angeles') {
 const key=zone+':'+t;if(dayCache.has(key))return dayCache.get(key);
 if(!dateFormatters.has(zone))dateFormatters.set(zone,new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}));
 const p=dateFormatters.get(zone).formatToParts(new Date(t));
 const v=Object.fromEntries(p.map(p=>[p.type,p.value])); const result=`${v.year}-${v.month}-${v.day}`;dayCache.set(key,result);return result;
}
export function shift(d,n){ return new Date(Date.parse(d+'T12:00:00Z')+n*DAY).toISOString().slice(0,10); }
export function week(d){ const dow=new Date(d+'T12:00:00Z').getUTCDay(); return shift(d,-((dow+6)%7)); }
export const uniq=a=>new Set(a.map(e=>e.person)).size;
export const ratio=(a,b)=>b?a/b:null;
export function median(a){const b=a.filter(Number.isFinite).sort((a,b)=>a-b);return b.length?(b[Math.floor((b.length-1)/2)]+b[Math.ceil((b.length-1)/2)])/2:null;}
export function normalize(raw){
 const seen=new Set(), saved=new Set();
 return raw.filter(e=>{
  if(seen.has(e.event_id))return false; seen.add(e.event_id);
  if(['training_session_created','quick_log_created'].includes(e.name)){
   const id=e.properties?.training_session_id||e.properties?.quick_log_id;
   if(!id)return false; const key=e.name+':'+id;
   if(saved.has(key))return false;saved.add(key);
  }
  return true;
 }).map(e=>{const properties={...e.properties};for(const k of ['auth_attempt_id','creation_attempt_id','training_session_id','quick_log_id'])if(typeof properties[k]==='string')properties[k]=properties[k].toLowerCase();return {...e,properties,t:Date.parse(e.occurred_at)};}).sort((a,b)=>a.t-b.t||a.seq-b.seq);
}
export function select(events,{start,end,zone,platform='all'}){
 return events.filter(e=>day(e.t,zone)>=start&&day(e.t,zone)<=end&&(platform==='all'||e.platform===platform));
}
export function summary(e){
 const match=n=>e.filter(e=>e.name===n), clicks=match('google_auth_clicked'), auth=match('auth_succeeded').filter(e=>e.properties.auth_mode==='interactive');
 const tap=match('quick_log_tapped'), saved=match('quick_log_created');
 const tapped=new Set(tap.map(e=>e.person));
 const attempts=new Set(tap.map(e=>e.properties.creation_attempt_id).filter(Boolean));
 const converted=new Set(saved.filter(e=>attempts.has(e.properties.creation_attempt_id)).map(e=>e.properties.creation_attempt_id));
 const savedUsers=new Set(saved.map(e=>e.person));
 return {openers:uniq(match('app_opened')),googleStarters:uniq(clicks),authAttempts:new Set(clicks.map(e=>e.properties.auth_attempt_id||e.event_id)).size,
 signIns:uniq(auth),googleSignIns:uniq(auth.filter(e=>e.properties.auth_provider==='google')),active:uniq(match('navigation_clicked')),
 creators:uniq(match('training_session_created')),sessions:new Set(match('training_session_created').map(e=>e.properties.training_session_id)).size,
 quickUsers:savedUsers.size,quickLogs:new Set(saved.map(e=>e.properties.quick_log_id)).size,quickTappers:tapped.size,
 quickConversion:ratio([...tapped].filter(x=>savedUsers.has(x)).length,tapped.size),quickAttemptConversion:ratio(converted.size,attempts.size),navigation:match('navigation_clicked').length};
}
export function series(events,filters,period='daily',metric='active'){
 const out=[];let d=period==='calendar'?week(filters.start):filters.start;
 while(d<=filters.end){
  const a=period==='rolling'?shift(d,-6):d,b=period==='calendar'?shift(d,6):d;
  const e=select(events,{...filters,start:period==='calendar'?(a<filters.start?filters.start:a):a,end:b>filters.end?filters.end:b});
  out.push({date:d,value:summary(e)[metric]});d=shift(d,period==='calendar'?7:1);
 }
 return out;
}
export function firstMap(events,markers=[]){
 const m=new Map();for(const f of markers)m.set(f.person+':'+f.name,{t:Date.parse(f.at),session_id:f.session_id});
 for(const e of events){const k=e.person+':'+e.name;if(!m.has(k)||e.t<m.get(k).t)m.set(k,{t:e.t,session_id:e.session_id});}
 return m;
}
export function funnel(events,filters,{window='session',cohort='new',mature=true,now=Date.now(),markers=[]}={}){
 const first=firstMap(events,markers), groups=new Map();
 for(const e of events){if(!groups.has(e.person))groups.set(e.person,[]);groups.get(e.person).push(e);}
 const selected=select(events,filters).filter(e=>e.name==='app_opened'); const entered=new Map();
 for(const e of selected){
  const accountCreated=first.get(e.person+':account_created')?.t;
  const isNew=e.t===first.get(e.person+':app_opened')?.t&&(accountCreated==null||accountCreated>=e.t);
  if(cohort==='new'&&!isNew||cohort==='returning'&&isNew)continue;
  if(!entered.has(e.person))entered.set(e.person,e);
 }
 const pending=[...entered.values()].filter(e=>window==='seven'&&e.t+7*DAY>now).length;
 const people=[...entered.values()].filter(e=>!mature||window!=='seven'||e.t+7*DAY<=now);
 const steps=[{name:'App opened',count:people.length,times:[],failures:0,cancellations:0},
 {name:'Google sign-in tapped',count:0,times:[],failures:0,cancellations:0},
 {name:'Verified Google sign-in',count:0,times:[],failures:0,cancellations:0},
 {name:'First training session',count:0,times:[],failures:0,cancellations:0},
 {name:'First quick log',count:0,times:[],failures:0,cancellations:0}];
 for(const open of people){
  const journey=(groups.get(open.person)||[]).filter(e=>e.t>=open.t&&e.t<=Math.min(now,open.t+7*DAY)&&(window!=='session'||e.session_id===open.session_id));
  const click=journey.find(e=>e.name==='google_auth_clicked');if(!click)continue;
  steps[1].count++;steps[1].times.push(click.t-open.t);
  const failures=journey.filter(e=>e.name==='auth_failed'&&e.properties.auth_attempt_id===click.properties.auth_attempt_id);
  if(failures.some(e=>e.properties.error_code==='cancelled'))steps[2].cancellations++;
  if(failures.some(e=>e.properties.error_code!=='cancelled'))steps[2].failures++;
  // A later successful retry may convert the same cohort member.
  const clicks=journey.filter(e=>e.name==='google_auth_clicked');
  const success=journey.find(e=>e.name==='auth_succeeded'&&e.properties.auth_mode==='interactive'&&e.properties.auth_provider==='google'&&clicks.some(c=>c.t<=e.t&&c.properties.auth_attempt_id===e.properties.auth_attempt_id));
  if(!success)continue;
  steps[2].count++;steps[2].times.push(success.t-click.t);
  for(const [idx,name]of [[3,'training_session_created'],[4,'quick_log_created']]){
   const marker=first.get(open.person+':'+name);
   const action=journey.find(e=>e.name===name&&e.t>=success.t&&e.t===marker?.t);
   if(action){steps[idx].count++;steps[idx].times.push(action.t-success.t);}
   if(journey.some(e=>e.t>=success.t&&e.name===(idx===3?'training_session_creation_failed':'quick_log_failed')))steps[idx].failures++;
  }
 }
 return {entered:entered.size,pending,steps:steps.map((s,i)=>{const denominator=i===0?s.count:steps[i>=3?2:i-1].count;return {...s,entering:denominator,conversion:ratio(s.count,denominator),dropoff:ratio(denominator-s.count,denominator),median:median(s.times)};})};
}
export function features(events,filters){
 const e=select(events,filters), weekEvents=select(events,{...filters,start:week(filters.end)});
 const active=new Set(weekEvents.filter(e=>e.name==='navigation_clicked').map(e=>e.person));
 const defs=[...['activity','training','goals','stats'].map(t=>({id:t,label:t==='stats'?'Stats':t[0].toUpperCase()+t.slice(1),kind:'Navigation',test:e=>e.name==='navigation_clicked'&&e.properties.tab_id===t})),
 {id:'sessions',label:'Create a session',kind:'Saved action',test:e=>e.name==='training_session_created'},
 {id:'quick',label:'Quick log',kind:'Saved action',test:e=>e.name==='quick_log_created'}];
 return defs.map(f=>{
  const used=e.filter(f.test), users=new Set(used.map(e=>e.person));
  const adopted=new Set(weekEvents.filter(f.test).filter(e=>active.has(e.person)).map(e=>e.person));
  const histories=new Map(); for(const x of e.filter(f.test)){if(!histories.has(x.person))histories.set(x.person,new Set());histories.get(x.person).add(week(day(x.t,filters.zone)));}
  const eligible=[...histories.values()].filter(w=>[...w].sort()[0]<week(filters.end));
  const repeated=eligible.filter(w=>w.size>1).length;
  return {...f,total:used.length,users:users.size,frequency:ratio(used.length,users.size),adoption:ratio(adopted.size,active.size),adopted:adopted.size,active:active.size,repeat:ratio(repeated,eligible.length),repeated,eligible:eligible.length};
 });
}
export function setupSteps(events,filters){const e=select(events,filters);return ['profile_setup','roll_call','widgets','stamps'].map(id=>({id,viewed:uniq(e.filter(e=>e.name==='onboarding_step_viewed'&&e.properties.step_id===id)),completed:uniq(e.filter(e=>e.name==='onboarding_step_completed'&&e.properties.step_id===id))}));}
