import { Component, Input, Output, EventEmitter, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { JsonPipe, DecimalPipe } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { firstValueFrom, forkJoin } from 'rxjs';
import { DistributedEventsService, HistoryEntry } from '../core/distributed-events.service';
import { ParticipantApiService } from '../core/participant-api.service';
import { LogisticsApiService } from '../core/logistics-api.service';
import { Participant, Logistics } from '../core/models';
import { apiErrorMessage } from '../core/api-error';
@Component({selector:'app-event-workspace',standalone:true,imports:[FormsModule,RouterLink,JsonPipe,DecimalPipe],template:`
<section class="workspace"><h2>Manage event</h2><a [routerLink]="['/events',eventId,'edit']">Edit metadata / check ownership</a>
<p>Event deletion is unavailable for CQRS-owned records. Linking a resource does not reserve it. Each resource belongs to at most one event.</p>
@if(error()){<p role="alert">{{error()}} <button (click)="load()">Retry</button></p>}
@if(busy()){<p role="status">Loading or saving?</p>}
<h3>Registered participants</h3>
@for(p of registered();track p.idPart){<div class="row"><span>{{p.prenom}} {{p.nom}} | {{p.tache}} {{p.active===false?'(archived)':''}}</span><button [disabled]="busy()" (click)="removeParticipant(p.idPart)">Remove registration</button></div>}
@if(!busy()&&!registered().length){<p>No registrations.</p>}
<label>Participant<select [(ngModel)]="participantId"><option [ngValue]="0">Select participant</option>@for(p of availablePeople();track p.idPart){<option [ngValue]="p.idPart">{{p.prenom}} {{p.nom}} | {{p.tache}}</option>}</select></label>
<button [disabled]="busy()||!participantId" (click)="register()">Register participant</button>
<h3>Associated logistics</h3>
@for(l of linked();track l.idLog){<div class="row"><span>{{l.description}} | {{l.quantite}} | {{l.prixUnit | number:'1.2-2'}} DT | {{l.reserve?'Reserved':'Not reserved'}} {{l.archived?'(archived)':''}}</span><button [disabled]="busy()" (click)="detach(l.idLog)">Remove association</button></div>}
@if(!error()){<p>Reserved associated cost: {{reservedCost() | number:'1.2-2'}} DT</p>}
<label>Resource<select [(ngModel)]="resourceId"><option [ngValue]="0">Select resource</option>@for(l of resources();track l.idLog){<option [ngValue]="l.idLog">{{l.description}} | {{l.reserve?'Reserved':'Not reserved'}}</option>}</select></label>
<button [disabled]="busy()||!resourceId" (click)="associate()">Associate resource</button><p>Change reservation status in <a routerLink="/logistics">Logistics</a>.</p>
<h3>Actual event history</h3><button (click)="loadHistory()">Retrieve stored history</button>
@if(historyError()){<p role="alert">{{historyError()}}</p>}
@for(h of history();track h.eventIdentifier){<details><summary>#{{h.sequence}} {{h.type}} | {{h.timestamp}}</summary><pre>{{h.payload|json}}</pre></details>}
</section>`,styles:[`.workspace{background:#fff;padding:24px;border-radius:18px;margin:22px 0}.row{display:flex;justify-content:space-between;gap:15px;flex-wrap:wrap;padding:12px 0;border-bottom:1px solid #e2e8f0}button,select{padding:9px;border:1px solid #cbd5e1;border-radius:8px;margin:5px}p[role=alert]{color:#991b1b}pre{overflow:auto}`]})
export class EventWorkspaceComponent implements OnInit{
 @Input({required:true})eventId=0;@Output()changed=new EventEmitter<void>();
 private api=inject(DistributedEventsService);private people=inject(ParticipantApiService);private logistics=inject(LogisticsApiService);
 registered=signal<Participant[]>([]);availablePeople=signal<Participant[]>([]);linked=signal<Logistics[]>([]);resources=signal<Logistics[]>([]);history=signal<HistoryEntry[]>([]);reservedCost=signal(0);historyError=signal('');busy=signal(false);error=signal('');participantId=0;resourceId=0;
 ngOnInit(){void this.load();}
 async load(){this.busy.set(true);this.error.set('');try{const r=await firstValueFrom(forkJoin({registered:this.api.participants(this.eventId),people:this.people.getAll(),linked:this.api.logistics(this.eventId),resources:this.logistics.getAll(),cost:this.api.cost(this.eventId)}));this.reservedCost.set(r.cost.coutLogistiqueReservee);this.registered.set(r.registered);this.availablePeople.set(r.people.filter(p=>p.active!==false&&!r.registered.some(x=>x.idPart===p.idPart)));this.linked.set(r.linked);this.resources.set(r.resources.filter(l=>!r.linked.some(x=>x.idLog===l.idLog)));}catch(e){this.error.set(apiErrorMessage(e,'Associations unavailable.'));this.registered.set([]);this.linked.set([]);this.availablePeople.set([]);this.resources.set([]);}finally{this.busy.set(false);}}
 private async mutate(action:ReturnType<DistributedEventsService['register']>){this.busy.set(true);try{await firstValueFrom(action);this.participantId=0;this.resourceId=0;await this.load();this.changed.emit();}catch(e){this.error.set(apiErrorMessage(e,'Operation rejected.'));}finally{this.busy.set(false);}}
 register(){void this.mutate(this.api.register(this.eventId,this.participantId));} associate(){void this.mutate(this.api.associate(this.eventId,this.resourceId));}
 removeParticipant(id:number){if(confirm('Remove this registration? Historical feedback is retained.'))void this.mutate(this.api.unregister(this.eventId,id));}
 detach(id:number){if(confirm('Remove this logistics association? The resource reservation is unchanged.'))void this.mutate(this.api.detach(this.eventId,id));}
 async loadHistory(){this.historyError.set('');try{this.history.set(await firstValueFrom(this.api.history(this.eventId)));}catch(e){this.history.set([]);this.historyError.set(e instanceof HttpErrorResponse&&e.status===404?'No CQRS history: legacy-owned or unknown event.':apiErrorMessage(e,'Stored event history unavailable.'));}}
}
