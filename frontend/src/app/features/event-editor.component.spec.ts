import { TestBed } from '@angular/core/testing';
import { ActivatedRoute, provideRouter } from '@angular/router';
import { EventEditorComponent } from './event-editor.component';
import { DistributedEventsService } from '../core/distributed-events.service';
describe('Event command form validation',()=>{
 it('rejects backwards dates without issuing a write',async()=>{const create=vi.fn();TestBed.configureTestingModule({providers:[provideRouter([]),{provide:ActivatedRoute,useValue:{snapshot:{paramMap:{get:()=>null}}}},{provide:DistributedEventsService,useValue:{create}}]});const c=TestBed.createComponent(EventEditorComponent).componentInstance;c.data={description:'Bad',dateDebut:'2020-02-01',dateFin:'2020-01-01',cout:10};await c.save();expect(create).not.toHaveBeenCalled();expect(c.error()).toContain('valid dates');});
});
