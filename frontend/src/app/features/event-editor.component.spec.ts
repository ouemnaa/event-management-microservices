import { TestBed } from '@angular/core/testing';
import { ActivatedRoute, provideRouter } from '@angular/router';
import { EventEditorComponent } from './event-editor.component';
import { DistributedEventsService } from '../core/distributed-events.service';
import { HttpErrorResponse } from '@angular/common/http';
import { of, throwError } from 'rxjs';
describe('Event command form validation', () => {
  it('locks accepted metadata while waiting for its projection', async () => {
    TestBed.configureTestingModule({providers:[provideRouter([]),{provide:ActivatedRoute,useValue:{snapshot:{paramMap:{get:()=>null}}}},{provide:DistributedEventsService,useValue:{}}]});
    const fixture=TestBed.createComponent(EventEditorComponent);
    fixture.componentInstance.pendingId.set(7);
    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();
    expect(Array.from(fixture.nativeElement.querySelectorAll('input') as NodeListOf<HTMLInputElement>).every(input=>input.disabled)).toBe(true);
    expect(fixture.nativeElement.textContent).toContain('Do not submit it again');
  });
  it('does not mislabel an unknown Event as a legacy-owned Event', async () => { TestBed.configureTestingModule({ providers: [provideRouter([]), { provide: ActivatedRoute, useValue: { snapshot: { paramMap: { get: () => '999' } } } }, { provide: DistributedEventsService, useValue: { metadata: () => throwError(() => new HttpErrorResponse({ status: 404, error: { message: 'Event not found' } })) } }] }); const c = TestBed.createComponent(EventEditorComponent).componentInstance; c.ngOnInit(); await vi.waitFor(() => expect(c.loading()).toBe(false)); expect(c.legacy()).toBe(false); expect(c.ownershipBlocked()).toBe(true); expect(c.error()).toBe('Event not found'); });
  it('recognizes legacy ownership only after metadata was found', async () => { TestBed.configureTestingModule({ providers: [provideRouter([]), { provide: ActivatedRoute, useValue: { snapshot: { paramMap: { get: () => '9' } } } }, { provide: DistributedEventsService, useValue: { metadata: () => of({ description: 'Legacy', dateDebut: '2020-01-01', dateFin: '2020-01-02', cout: 10 }), query: () => throwError(() => new HttpErrorResponse({ status: 404 })) } }] }); const c = TestBed.createComponent(EventEditorComponent).componentInstance; c.ngOnInit(); await vi.waitFor(() => expect(c.loading()).toBe(false)); expect(c.legacy()).toBe(true); expect(c.ownershipBlocked()).toBe(false); });
  it('rejects backwards dates without issuing a write', async () => { const create = vi.fn(); TestBed.configureTestingModule({ providers: [provideRouter([]), { provide: ActivatedRoute, useValue: { snapshot: { paramMap: { get: () => null } } } }, { provide: DistributedEventsService, useValue: { create } }] }); const c = TestBed.createComponent(EventEditorComponent).componentInstance; c.data = { description: 'Bad', dateDebut: '2020-02-01', dateFin: '2020-01-01', cout: 10 }; await c.save(); expect(create).not.toHaveBeenCalled(); expect(c.error()).toContain('valid dates'); });
});
