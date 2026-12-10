import { Component, OnDestroy, OnInit, inject, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { HttpErrorResponse } from '@angular/common/http';
import { ArchitectureLabService, LabExecution, LabScenario, LabSnapshot } from './architecture-lab.service';

@Component({selector:'app-architecture-lab',standalone:true,imports:[CommonModule,RouterLink],templateUrl:'./architecture-lab.component.html',styleUrl:'./architecture-lab.component.scss'})
export class ArchitectureLabComponent implements OnInit,OnDestroy {
 private api=inject(ArchitectureLabService);
 readonly snapshot=signal<LabSnapshot|null>(null);readonly loading=signal(false);readonly error=signal('');
 readonly history=signal<LabExecution[]>([]);readonly selected=signal<LabExecution|null>(null);readonly running=signal(false);
 readonly confirmation=signal<LabScenario|null>(null);readonly cancellation=signal(false);
 readonly evidence=signal<{title:string;source:string;recordedDate:string;file:string}[]>([]);
 readonly tab=signal('all');private poll:ReturnType<typeof setTimeout>|undefined;private destroyed=false;private readFailures=0;
 readonly business=[['events-service','Events','CQRS + associations'],['participant-service','Participants','Directory + archival'],['logistics-client','Logistics client','OpenFeign + resilience'],['logistics-service','Logistics A','Resources + reservations'],['logistics-replica','Logistics B','Same owning database'],['feedback-service','Feedback','Eligibility + ratings'],['statistics-service','Statistics','Read composition · stateless']];
 readonly databases=[['events_db','Events'],['participants_db','Participants'],['logistics_db','Logistics A + B'],['feedback_db','Feedback']];
 ngOnInit():void{void this.refresh();}
 ngOnDestroy():void{this.destroyed=true;if(this.poll)clearTimeout(this.poll);}
 async refresh(){
  this.loading.set(true);this.error.set('');
  try{const [snapshot,history,evidence]=await Promise.all([firstValueFrom(this.api.status()),firstValueFrom(this.api.history()),firstValueFrom(this.api.evidence())]);if(this.destroyed)return;this.snapshot.set(snapshot);this.history.set(history);this.evidence.set(evidence);const active=history.find(r=>['RUNNING','QUEUED'].includes(r.status));if(active&&!this.running()){this.selected.set(active);this.running.set(true);this.schedule(active.id);}}
  catch(error){this.error.set(error instanceof HttpErrorResponse&&error.status===404?'Architecture Lab is disabled. Ask the operator to start the application with the explicit local -ArchitectureLab mode. No privileged operation is available.':this.message(error));}
  finally{this.loading.set(false);}
 }
 node(id:string){return this.snapshot()?.nodes.find(n=>n.id===id);}
 health(id:string){return this.node(id)?.health??'NOT OBSERVED';}
 observedUp(){return this.snapshot()?.nodes.filter(n=>n.health==='UP').length??0;}
 scenarios(){return this.snapshot()?.scenarios.filter(s=>this.tab()==='all'||(this.tab()==='disruptive'?s.disruptive:!s.disruptive))??[];}
 async launch(scenario:LabScenario){if(this.running())return;if(scenario.disruptive){this.confirmation.set(scenario);return;}await this.execute(scenario,false);}
 async confirm(){const scenario=this.confirmation();this.confirmation.set(null);if(scenario)await this.execute(scenario,true);}
 async execute(scenario:LabScenario,confirmed:boolean){
  this.error.set('');this.running.set(true);this.cancellation.set(false);
  try{const job=await firstValueFrom(this.api.execute(scenario.id,confirmed));this.selected.set({id:job.id,scenario:scenario.id,status:'QUEUED',source:'FRESH_LIVE',durationMs:0,requests:[],assertions:[]});this.readFailures=0;this.schedule(job.id);}
  catch(error){this.running.set(false);this.error.set(this.message(error));}
 }
 private schedule(id:string){if(this.destroyed)return;this.poll=setTimeout(()=>void this.update(id),1200);}
 private async update(id:string){
  try{const job=await firstValueFrom(this.api.run(id));if(this.destroyed)return;this.readFailures=0;this.error.set('');this.selected.set(job);if(['RUNNING','QUEUED'].includes(job.status)){this.schedule(id);}else{this.running.set(false);await this.refresh();}}
  catch(error){if(error instanceof HttpErrorResponse&&[0,404,500,502,503,504].includes(error.status)&&++this.readFailures<=3&&!this.destroyed){this.error.set('Execution read interrupted. Retrying the read only; no experiment is resubmitted.');this.schedule(id);}else{this.error.set(this.message(error)+' Execution state is unknown; no scenario was resubmitted.');this.running.set(false);}}
 }
 async cancel(){const job=this.selected();if(!job||!this.running())return;try{await firstValueFrom(this.api.cancel(job.id));this.cancellation.set(true);}catch(error){this.error.set(this.message(error));}}
 select(job:LabExecution){if(this.running()&&this.selected()?.id!==job.id)return;this.selected.set(job);}
 distribution(){return Object.entries(this.selected()?.details?.distribution??{}).map(([port,count])=>({port,count}));}
 width(count:number){const max=Math.max(1,...this.distribution().map(x=>x.count));return count/max*100;}
 exportReport(){const job=this.selected();if(!job)return;const url=URL.createObjectURL(new Blob([JSON.stringify(job,null,2)],{type:'application/json'}));const a=document.createElement('a');a.href=url;a.download='eventra-lab-'+job.id+'.json';a.click();URL.revokeObjectURL(url);}
 title(id:string){return this.snapshot()?.scenarios.find(s=>s.id===id)?.title??id;}
 format(details:unknown){return details==null?'':JSON.stringify(details,null,2);}
 private message(error:unknown){if(error instanceof HttpErrorResponse){if(error.status===409)return 'Another test is active, confirmation is missing, or the application is stopping. Refresh execution history before retrying.';if(error.status===429)return 'Request rate limited. Wait and retry the read; writes are never resubmitted automatically.';if(error.status===401||error.status===403)return 'Gateway authentication or local demonstration permission rejected the request.';return 'Architecture Lab request failed. The service may be unavailable or timed out. No successful result is assumed.';}return 'Architecture Lab request failed. Retry the read to inspect actual state.';}
}
