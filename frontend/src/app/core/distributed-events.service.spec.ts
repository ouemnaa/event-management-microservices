import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { of } from 'rxjs';
import { HttpResponse } from '@angular/common/http';
import { DistributedEventsService, EventWrite } from './distributed-events.service';
describe('Distributed Events contracts',()=>{
 let api:DistributedEventsService;let http:HttpTestingController;
 const data:EventWrite={description:'Conference',dateDebut:'2020-01-01',dateFin:'2020-01-02',cout:50};
 beforeEach(()=>{TestBed.configureTestingModule({providers:[provideHttpClient(),provideHttpClientTesting()]});api=TestBed.inject(DistributedEventsService);http=TestBed.inject(HttpTestingController);});
 afterEach(()=>http.verify());
 it('sends creates only to CQRS command API through same-origin Gateway',()=>{api.create(data).subscribe();const r=http.expectOne('/api/api/v1/events/cqrs/commands');expect(r.request.method).toBe('POST');expect(r.request.body).toEqual(data);r.flush({idEvent:7,status:'COMMITTED_PROJECTION_PENDING'});});
 it('loads all registered participant pages rather than nested relationships',()=>{let count=0;api.participants(7).subscribe(p=>count=p.length);http.expectOne('/api/api/v1/events/7/participants?page=0&size=100').flush(Array.from({length:100},(_,idPart)=>({idPart})));http.expectOne('/api/api/v1/events/7/participants?page=1&size=100').flush([{idPart:101}]);expect(count).toBe(101);});
 it('polls pending and stale projections until all submitted metadata matches',async()=>{let calls=0;vi.spyOn(api,'query').mockImplementation(()=>of(new HttpResponse({status:++calls===1?202:200,body:calls===1?{status:'NOT_PROJECTED'}:{idEvent:7,...data,description:calls===2?'Old':'Conference'}})));const e=await api.waitForProjection(7,data,4,0);expect(e.description).toBe('Conference');expect(calls).toBe(3);});
 it('bounds polling and never resubmits a command',async()=>{vi.spyOn(api,'query').mockReturnValue(of(new HttpResponse({status:202,body:{status:'NOT_PROJECTED'}})));const create=vi.spyOn(api,'create');await expect(api.waitForProjection(7,data,2,0)).rejects.toThrow('projection is still pending');expect(create).not.toHaveBeenCalled();});
 it('propagates unavailable query errors instead of fabricating metadata',async()=>{const pending=api.waitForProjection(7,data,2,0);http.expectOne('/api/api/v1/events/cqrs/queries/7').flush({message:'Unavailable'},{status:503,statusText:'Unavailable'});await expect(pending).rejects.toMatchObject({status:503});});
});
