import {DAY} from './metrics.mjs';
// Deterministic, synthetic journeys. Never sent to the collector or database.
export function demoData(now=Date.now()){
 let seed=9163,seq=0;const random=()=>((seed=(seed*1664525+1013904223)>>>0)/4294967296),events=[];
 const add=(p,n,t,session,properties={},platform='ios')=>events.push({seq:++seq,event_id:`sample-${seq}`,person:p,name:n,occurred_at:new Date(t).toISOString(),received_at:new Date(t+1000).toISOString(),session_id:session,platform,screen:'activity',source:n.endsWith('_created')?'backend':n==='auth_succeeded'?'auth':'frontend',properties});
 const end=new Date(now).setUTCHours(6,0,0,0);
 for(let i=0;i<520;i++){
  const p='sample-user-'+i,joined=end-Math.floor(random()*84)*DAY+Math.floor(random()*14)*3600000,session='sample-session-'+i,attempt='sample-auth-'+i;
  if(joined>now)continue;
  add(p,'app_opened',joined,session);
  if(random()<.81){
   add(p,'google_auth_clicked',joined+22000,session,{auth_attempt_id:attempt,auth_provider:'google'});
   if(random()<.88){
    add(p,'auth_succeeded',joined+46000,session,{auth_attempt_id:attempt,auth_provider:'google',auth_mode:'interactive'});
    add(p,'onboarding_step_viewed',joined+47000,session,{step_id:'profile_setup'});
    if(random()<.91){
     add(p,'onboarding_step_completed',joined+98000,session,{step_id:'profile_setup'});
     for(const step of ['roll_call','widgets','stamps']){add(p,'onboarding_step_viewed',joined+100000,session,{step_id:step});if(random()<.83)add(p,'onboarding_step_completed',joined+130000,session,{step_id:step});}
    }
    if(random()<.61){const id='sample-training-'+i;add(p,'training_session_creation_started',joined+180000,session,{creation_attempt_id:id,attempt_stage:'save'});add(p,'training_session_created',joined+205000,session,{creation_attempt_id:id,training_session_id:id});}
    if(random()<.55){const id='sample-quick-'+i;add(p,'quick_log_tapped',joined+230000,session,{creation_attempt_id:id});add(p,'quick_log_created',joined+232000,session,{creation_attempt_id:id,quick_log_id:id});}
    for(let t=joined+DAY;t<now;t+=DAY){
     if(random()>.20+(i%4)*.09)continue;
     const s=session+'-'+t;add(p,'app_opened',t,s);add(p,'auth_succeeded',t+1000,s,{auth_mode:'restored',auth_provider:'google'});
     for(let k=0;k<1+Math.floor(random()*7);k++){const tab=['activity','activity','training','training','goals','stats'][Math.floor(random()*6)];add(p,'navigation_clicked',t+5000+k*120000,s,{tab_id:tab});}
     if(random()<.28){const id='sample-training-'+i+'-'+t;add(p,'training_session_creation_started',t+800000,s,{creation_attempt_id:id,attempt_stage:'save'});if(random()<.94)add(p,'training_session_created',t+820000,s,{creation_attempt_id:id,training_session_id:id});else add(p,'training_session_creation_failed',t+820000,s,{creation_attempt_id:id,error_code:'network',failure_stage:'server_request'});}
     if(random()<.40){const id='sample-quick-'+i+'-'+t;add(p,'quick_log_tapped',t+1000000,s,{creation_attempt_id:id});if(random()<.96)add(p,'quick_log_created',t+1002000,s,{creation_attempt_id:id,quick_log_id:id});else add(p,'quick_log_failed',t+1001000,s,{creation_attempt_id:id,error_code:'network'});}
    }
   }else add(p,'auth_failed',joined+45000,session,{auth_attempt_id:attempt,error_code:random()<.6?'cancelled':'auth_rejected'});
  }
 }
 return {events:events.filter(e=>Date.parse(e.occurred_at)<=now),firsts:[],server_time:new Date(now).toISOString(),settings:{timezone:'America/Los_Angeles',retention_days:180,environment:'sample'}};
}
