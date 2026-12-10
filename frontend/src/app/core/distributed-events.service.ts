import { HttpClient, HttpResponse } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { Observable, firstValueFrom, expand, EMPTY, reduce } from 'rxjs';
import { API_BASE_URL } from './api-base-url';
import { Event, Participant, Logistics } from './models';
export type EventWrite = Omit<Event, 'idEvent'>;
export interface CommandAccepted { idEvent: number; aggregateId: string; status: string; queryUrl: string; }
export interface HistoryEntry { eventIdentifier: string; sequence: number; timestamp: string; type: string; payload: EventWrite; }
@Injectable({ providedIn: 'root' })
export class DistributedEventsService {
  private http = inject(HttpClient); private base = inject(API_BASE_URL);
  private path(id?: number) { return `${this.base}/api/v1/events${id === undefined ? '' : '/' + id}`; }
  metadata(id: number) { return this.http.get<Event>(this.path(id)); }
  query(id: number) { return this.http.get<Event | { status: string }>(`${this.path()}/cqrs/queries/${id}`, { observe: 'response' }); }
  history(id: number) { return this.http.get<HistoryEntry[]>(`${this.path()}/cqrs/queries/${id}/history`); }
  status() { return this.http.get<{ axonConnected: boolean; projectionRunning: boolean; projectionError: boolean }>(`${this.path()}/cqrs/status`); }
  create(data: EventWrite) { return this.http.post<CommandAccepted>(`${this.path()}/cqrs/commands`, data); }
  update(id: number, data: EventWrite) { return this.http.put<CommandAccepted>(`${this.path()}/cqrs/commands/${id}`, data); }
  participants(id: number): Observable<Participant[]> {
    const page = (index: number) => this.http.get<Participant[]>(`${this.path(id)}/participants`, { params: { page: index, size: 100 } });
    return page(0).pipe(expand((items, index) => items.length === 100 ? page(index + 1) : EMPTY), reduce((all, items) => [...all, ...items], [] as Participant[]));
  }
  register(id: number, participant: number) { return this.http.post<void>(`${this.path(id)}/participants/${participant}`, null); }
  unregister(id: number, participant: number) { return this.http.delete<void>(`${this.path(id)}/participants/${participant}`); }
  cost(id: number) { return this.http.get<{ coutLogistiqueReservee: number }>(`${this.path(id)}/logistics/cost`); }
  logistics(id: number) { return this.http.get<Logistics[]>(`${this.path(id)}/logistics`); }
  associate(id: number, resource: number) { return this.http.post<void>(`${this.path(id)}/logistics/${resource}`, null); }
  detach(id: number, resource: number) { return this.http.delete<void>(`${this.path(id)}/logistics/${resource}`); }
  async waitForProjection(id: number, expected: EventWrite, attempts = 30, delayMs = 500): Promise<Event> {
    for (let attempt = 0; attempt < attempts; attempt++) {
      const response = await firstValueFrom(this.query(id));
      if (response.status === 200 && response.body && 'description' in response.body) {
        const e = response.body;
        if (e.description === expected.description.trim() && e.dateDebut === expected.dateDebut && e.dateFin === expected.dateFin && e.cout === expected.cout) return e;
      }
      if (attempt + 1 < attempts) await new Promise(resolve => setTimeout(resolve, delayMs));
    }
    throw new Error(`Command accepted for Event #${id}, but projection is still pending. Inspect history before submitting again.`);
  }
}
