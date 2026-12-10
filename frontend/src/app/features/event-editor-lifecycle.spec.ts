import { TestBed } from '@angular/core/testing';
import { ActivatedRoute, provideRouter } from '@angular/router';
import { of } from 'rxjs';
import { EventEditorComponent } from './event-editor.component';
import { DistributedEventsService } from '../core/distributed-events.service';

describe('Event editor lifecycle', () => {
 it('uses a void Angular lifecycle hook and completes ownership loading', async () => {
  const metadata={description:'Conference',dateDebut:'2020-01-01',dateFin:'2020-01-02',cout:10};
  const query=vi.fn(()=>of(metadata));
  TestBed.configureTestingModule({providers:[provideRouter([]),{provide:ActivatedRoute,useValue:{snapshot:{paramMap:{get:()=> '8'}}}},{provide:DistributedEventsService,useValue:{metadata:()=>of(metadata),query}}]});
  const fixture=TestBed.createComponent(EventEditorComponent);
  expect(fixture.componentInstance.ngOnInit()).toBeUndefined();
  await vi.waitFor(()=>expect(fixture.componentInstance.loading()).toBe(false));
  expect(query).toHaveBeenCalledWith(8);
  expect(fixture.componentInstance.data).toEqual(metadata);
  expect(fixture.componentInstance.ownershipBlocked()).toBe(false);
 });
});
