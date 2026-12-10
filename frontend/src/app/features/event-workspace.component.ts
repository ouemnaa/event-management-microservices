import { ConfirmationService } from '../core/confirmation.service';
import { IconComponent } from '../core/icon.component';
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
@Component({ selector: 'app-event-workspace', standalone: true, imports: [IconComponent, FormsModule, RouterLink, JsonPipe, DecimalPipe], templateUrl: './event-workspace.component.html', styles: [] })
export class EventWorkspaceComponent implements OnInit {
  private readonly confirmation = inject(ConfirmationService);
  @Input({ required: true }) eventId = 0; @Output() changed = new EventEmitter<void>();
  private api = inject(DistributedEventsService); private people = inject(ParticipantApiService); private logistics = inject(LogisticsApiService);
  registered = signal<Participant[]>([]); availablePeople = signal<Participant[]>([]); linked = signal<Logistics[]>([]); resources = signal<Logistics[]>([]); history = signal<HistoryEntry[]>([]); reservedCost = signal(0); historyError = signal(''); historyBusy = signal(false); historyLoaded = signal(false); cqrsStatus = signal<{ axonConnected: boolean; projectionRunning: boolean; projectionError: boolean } | null>(null); busy = signal(false); error = signal(''); participantId = 0; resourceId = 0;
  ngOnInit() { void this.load(); void this.loadHistory(); }
  async load() { this.busy.set(true); this.error.set(''); try { const r = await firstValueFrom(forkJoin({ registered: this.api.participants(this.eventId), people: this.people.getAll(), linked: this.api.logistics(this.eventId), resources: this.logistics.getAll(), cost: this.api.cost(this.eventId) })); this.reservedCost.set(r.cost.coutLogistiqueReservee); this.registered.set(r.registered); this.availablePeople.set(r.people.filter(p => p.active !== false && !r.registered.some(x => x.idPart === p.idPart))); this.linked.set(r.linked); this.resources.set(r.resources.filter(l => !r.linked.some(x => x.idLog === l.idLog))); } catch (e) { this.error.set(apiErrorMessage(e, 'Associations unavailable.')); this.registered.set([]); this.linked.set([]); this.availablePeople.set([]); this.resources.set([]); } finally { this.busy.set(false); } }
  private async mutate(action: ReturnType<DistributedEventsService['register']>) { this.busy.set(true); try { await firstValueFrom(action); this.participantId = 0; this.resourceId = 0; await this.load(); this.changed.emit(); } catch (e) { this.error.set(apiErrorMessage(e, 'Operation rejected.')); } finally { this.busy.set(false); } }
  register() { void this.mutate(this.api.register(this.eventId, this.participantId)); } associate() { void this.mutate(this.api.associate(this.eventId, this.resourceId)); }
  async removeParticipant(id: number) { if (await this.confirmation.confirm('Remove this registration? Historical feedback is retained.', 'Remove registration')) void this.mutate(this.api.unregister(this.eventId, id)); }
  async detach(id: number) { if (await this.confirmation.confirm('Remove this logistics association? The resource reservation is unchanged.', 'Remove association')) void this.mutate(this.api.detach(this.eventId, id)); }
  async loadHistory() { this.historyError.set(''); this.historyBusy.set(true); this.historyLoaded.set(false); this.cqrsStatus.set(null); try { this.cqrsStatus.set(await firstValueFrom(this.api.status())); this.history.set(await firstValueFrom(this.api.history(this.eventId))); } catch (e) { this.history.set([]); this.historyError.set(e instanceof HttpErrorResponse && e.status === 404 ? 'No CQRS history: legacy-owned or unknown event.' : apiErrorMessage(e, 'Stored event history unavailable.')); } finally { this.historyBusy.set(false); this.historyLoaded.set(true); } }
}
