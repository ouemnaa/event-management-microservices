import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { Subject, of, throwError } from 'rxjs';
import { HttpErrorResponse } from '@angular/common/http';
import { DashboardComponent } from './dashboard.component';
import { EventsApiService } from '../core/events-api.service';
describe('Dashboard data states',()=>{
 const summary={nbEvents:0,nbEventsAVenir:0,nbParticipants:0,nbLogistics:0,nbLogisticsReservees:0,tauxReservation:0,coutTotalLogistiqueReservee:0,participantsParTache:{},nbFeedbacks:0};
 it('keeps loading visible until actual API results arrive',()=>{const pending=new Subject();TestBed.configureTestingModule({providers:[provideRouter([]),{provide:EventsApiService,useValue:{getSummary:()=>pending,getEvents:()=>of([])}}]});const fixture=TestBed.createComponent(DashboardComponent);fixture.detectChanges();expect(fixture.componentInstance.loading()).toBe(true);pending.next(summary);pending.complete();fixture.detectChanges();expect(fixture.componentInstance.loading()).toBe(false);expect(fixture.nativeElement.textContent).toContain('No events found');});
 it('clears stale statistics on dependency failure and provides retry',()=>{TestBed.configureTestingModule({providers:[provideRouter([]),{provide:EventsApiService,useValue:{getSummary:()=>throwError(()=>new HttpErrorResponse({status:503,error:{message:'Statistics dependency unavailable'}})),getEvents:()=>of([])}}]});const fixture=TestBed.createComponent(DashboardComponent);fixture.componentInstance.summary.set(summary);fixture.detectChanges();expect(fixture.componentInstance.summary()).toBeNull();expect(fixture.nativeElement.textContent).toContain('Statistics dependency unavailable');expect(fixture.nativeElement.textContent).toContain('Retry');expect(fixture.nativeElement.textContent).not.toContain('Total Events');});
});
