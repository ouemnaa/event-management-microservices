import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { Observable, switchMap } from 'rxjs';
import { API_BASE_URL } from './api-base-url';
import { Participant, Tache } from './models';

@Injectable({ providedIn: 'root' })
export class ParticipantApiService {
  private readonly http = inject(HttpClient);
  private readonly base = inject(API_BASE_URL).replace(/\/$/, '');

  getAll(): Observable<Participant[]> {
    return this.http.get<Participant[]>(`${this.base}/api/v1/participants`);
  }

  getById(id: number): Observable<Participant> {
    return this.http.get<Participant>(`${this.base}/api/v1/participants/${id}`);
  }

  create(participant: Omit<Participant, 'idPart'>): Observable<Participant> {
    return this.http.post<Participant>(`${this.base}/api/v1/participants`, participant);
  }

  update(id: number, participant: Partial<Participant>): Observable<Participant> {
    return this.http.put<Participant>(`${this.base}/api/v1/participants/${id}`, participant);
  }

  changeTache(id: number, tache: Tache): Observable<Participant> {
    return this.getById(id).pipe(switchMap(p => this.update(id, { nom: p.nom, prenom: p.prenom, tache })));
  }

  delete(id: number): Observable<void> {
    return this.http.delete<void>(`${this.base}/api/v1/participants/${id}`);
  }
}
