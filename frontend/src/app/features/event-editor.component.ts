import { IconComponent } from '../core/icon.component';
import { Component, inject, signal, OnInit } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { HttpErrorResponse } from '@angular/common/http';
import { DistributedEventsService, EventWrite } from '../core/distributed-events.service';
import { apiErrorMessage } from '../core/api-error';
@Component({
standalone: true, imports: [IconComponent, FormsModule, RouterLink], template: `
<section class="workspace event-editor"><a class="back-link" routerLink="/events"><app-icon name="arrow" />Back to Events</a><div><span class="eyebrow">EVENT STUDIO</span><h1>{{ id ? 'Update event' : 'Create event' }}</h1></div>
<p class="event-form-intro">Metadata changes are recorded as domain events. Deletion of CQRS events is unavailable to preserve history and dependent records.</p>
@if(error()){<p class="alert-error" role="alert">{{error()}}</p>}
@if(pendingId()){<p role="status">Command accepted for Event #{{pendingId()}}. Waiting for its projection. Do not submit it again.</p><button type="button" [disabled]="busy()" (click)="resumeProjection()">Check projection again</button>}
@if(loading()){<p role="status">Checking event ownership...</p>}
<form #form="ngForm" (ngSubmit)="save()">
<label>Description<input name="description" [(ngModel)]="data.description" required maxlength="255" [disabled]="busy()||legacy()||pendingId()>0" /></label>
<label>Start date<input type="date" name="start" [(ngModel)]="data.dateDebut" required [disabled]="busy()||legacy()||pendingId()>0" /></label>
<label>End date<input type="date" name="end" [(ngModel)]="data.dateFin" required [min]="data.dateDebut" [disabled]="busy()||legacy()||pendingId()>0" /></label>
<label>Event budget (DT)<input type="number" name="cost" [(ngModel)]="data.cout" required min="0" max="999999999999.99" step="0.01" [disabled]="busy()||legacy()||pendingId()>0" /></label>
@if(legacy()){<p>This is a legacy-owned event. Its metadata cannot be updated through Axon without an explicit migration. Its registrations, Logistics and Feedback remain available.</p>}
<button type="submit" [disabled]="form.invalid||busy()||loading()||legacy()||ownershipBlocked()||pendingId()">{{busy()?'Saving and waiting for projection...':'Save event'}}</button>
</form></section>`, styles: []
})
export class EventEditorComponent implements OnInit {
  private api = inject(DistributedEventsService); private route = inject(ActivatedRoute); private router = inject(Router);
  id = Number(this.route.snapshot.paramMap.get('id')) || 0;
  data: EventWrite = { description: '', dateDebut: '', dateFin: '', cout: 0 };
  ownershipBlocked = signal(false); loading = signal(false); busy = signal(false); legacy = signal(false); error = signal(''); pendingId = signal(0);
  ngOnInit(): void { void this.initialize(); }
  private async initialize() {
    if (!this.id) { return; }
    this.loading.set(true);
    let metadataLoaded = false;
    try { const metadata = await firstValueFrom(this.api.metadata(this.id)); metadataLoaded = true; this.data = { description: metadata.description, dateDebut: metadata.dateDebut, dateFin: metadata.dateFin, cout: metadata.cout }; await firstValueFrom(this.api.query(this.id)); }
    catch (e) { if (metadataLoaded && e instanceof HttpErrorResponse && e.status === 404) this.legacy.set(true); else { this.ownershipBlocked.set(true); this.error.set(apiErrorMessage(e, 'Event ownership unavailable; reload before editing.')); } } finally { this.loading.set(false); } }
  async resumeProjection() { this.busy.set(true); try { await this.api.waitForProjection(this.pendingId(), this.data); await this.router.navigate(['/events', this.pendingId()]); } catch (e) { this.error.set(e instanceof Error ? e.message : 'Projection unavailable.'); } finally { this.busy.set(false); } }
  async save() {
    if (this.busy() || this.loading() || this.pendingId() || this.legacy() || this.ownershipBlocked()) return;
    if (!this.data.description.trim() || !this.data.dateDebut || !this.data.dateFin || this.data.dateFin < this.data.dateDebut || this.data.cout < 0 || !Number.isFinite(this.data.cout) || Math.abs(this.data.cout * 100 - Math.round(this.data.cout * 100)) > 0.0001) { this.error.set('Enter a description, valid dates and a nonnegative amount with at most two decimals.'); return; }
    this.busy.set(true); this.error.set('');
    try { const accepted = await firstValueFrom(this.id ? this.api.update(this.id, this.data) : this.api.create(this.data)); this.pendingId.set(accepted.idEvent); await this.api.waitForProjection(accepted.idEvent, this.data); await this.router.navigate(['/events', accepted.idEvent]); }
    catch (e) { this.error.set(e instanceof Error && !(e instanceof HttpErrorResponse) ? e.message : apiErrorMessage(e, 'Command failed or outcome uncertain. Inspect event history before retrying.')); }
    finally { this.busy.set(false); }
  }
}
