import { Injectable, inject } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { API_BASE_URL } from '../core/api-base-url';

export interface LabScenario { id:string; title:string; concept:string; expected:string; disruptive:boolean; }
export interface LabNode { id:string; health:string; registered?:boolean; port?:number; owner?:string; source?:string; recovery?:string; restartAttempts?:number; }
export interface LabSnapshot { observedAt:string; enabled:boolean; nodes:LabNode[]; links:Record<string,string>; recovery:{enabled:boolean;heartbeat:string}; scenarios:LabScenario[]; }
export interface LabExecution {
 id:string; scenario:string; status:string; source:string; started?:string; finished?:string; durationMs:number;
 sourceRevision?:{commit:string;workingTreeDirty:boolean;runtimeArtifacts:Record<string,string>};
 requests:{method:string;path:string;status:number;durationMs:number|null;traceId:string|null;batch?:string}[];
 assertions:{name:string;passed:boolean;details?:unknown}[];
 cleanup?:{name:string;restored:boolean;previousPid?:number;replacementPid?:number;detectionMs?:number;restartMs?:number;totalMs?:number}[];
 details?:{distribution?:Record<string,number>;rateCodes?:number[];transitions?:string[];retained?:string;phase?:string};
 traces?:{traceId:string;url:string;services:string[];spanCount:number}[];createdEventIds?:number[];error?:string;
}
@Injectable({providedIn:'root'})
export class ArchitectureLabService {
 private http=inject(HttpClient);
 private base=inject(API_BASE_URL).replace(/\/$/,'')+'/lab';
 status(){return this.http.get<LabSnapshot>(this.base+'/status');}
 history(){return this.http.get<LabExecution[]>(this.base+'/runs');}
 evidence(){return this.http.get<{title:string;source:string;recordedDate:string;file:string}[]>(this.base+'/evidence');}
 run(id:string){return this.http.get<LabExecution>(this.base+'/runs/'+encodeURIComponent(id));}
 execute(scenario:string,confirmed:boolean){return this.http.post<{id:string;scenario:string}>(this.base+'/runs',{scenario,confirmed});}
 cancel(id:string){return this.http.post(this.base+'/runs/'+encodeURIComponent(id)+'/cancel',{});}
}
