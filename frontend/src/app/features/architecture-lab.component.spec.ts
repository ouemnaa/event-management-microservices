import { TestBed } from '@angular/core/testing';
import { of, throwError } from 'rxjs';
import { HttpErrorResponse } from '@angular/common/http';
import { ArchitectureLabComponent } from './architecture-lab.component';
import { ArchitectureLabService, LabScenario, LabSnapshot } from './architecture-lab.service';

describe('Architecture Lab safety and honest result states',()=>{
 const fault:LabScenario={id:'database',title:'Database outage',concept:'Actual pool recovery',expected:'503 then recovery',disruptive:true};
 const snapshot:LabSnapshot={observedAt:'2026-01-01T00:00:00Z',enabled:true,nodes:[{id:'events-service',health:'UNKNOWN',registered:false}],links:{},recovery:{enabled:true,heartbeat:'2026-01-01T00:00:00Z'},scenarios:[fault]};
 function setup(overrides:Record<string,unknown>={}){const api={status:()=>of(snapshot),history:()=>of([]),evidence:()=>of([]),execute:vi.fn(()=>of({id:'test-id',scenario:'database'})),...overrides};TestBed.configureTestingModule({providers:[{provide:ArchitectureLabService,useValue:api}]});const fixture=TestBed.createComponent(ArchitectureLabComponent);return {fixture,component:fixture.componentInstance,api};}
 it('does not execute a disruptive operation until explicitly confirmed',async()=>{const {component,api}=setup();await component.launch(fault);expect(component.confirmation()).toEqual(fault);expect(api.execute).not.toHaveBeenCalled();component.ngOnDestroy();});
 it('submits confirmation once and leaves the result queued, not passed',async()=>{const {component,api}=setup();await component.launch(fault);await component.confirm();expect(api.execute).toHaveBeenCalledExactlyOnceWith('database',true);expect(component.selected()?.status).toBe('QUEUED');expect(component.running()).toBe(true);component.ngOnDestroy();});
 it('shows UNKNOWN health honestly and a real empty execution state',async()=>{const {fixture,component}=setup();fixture.detectChanges();await fixture.whenStable();fixture.detectChanges();expect(component.observedUp()).toBe(0);expect(component.health('missing')).toBe('NOT OBSERVED');expect(fixture.nativeElement.textContent).toContain('No fresh runs yet');expect(fixture.nativeElement.textContent).not.toContain('PASSED');component.ngOnDestroy();});
 it('explains disabled local mode without inventing a snapshot',async()=>{const {fixture,component}=setup({status:()=>throwError(()=>new HttpErrorResponse({status:404}))});fixture.detectChanges();await fixture.whenStable();fixture.detectChanges();expect(component.snapshot()).toBeNull();expect(fixture.nativeElement.textContent).toContain('Architecture Lab is disabled');component.ngOnDestroy();});
 it('does not resubmit a failed or rate-limited execution',async()=>{const execute=vi.fn(()=>throwError(()=>new HttpErrorResponse({status:429})));const {component}=setup({execute});await component.execute(fault,true);expect(execute).toHaveBeenCalledTimes(1);expect(component.error()).toContain('rate limited');expect(component.running()).toBe(false);component.ngOnDestroy();});
 it('uses observed distribution counts rather than an assumed equal split',()=>{const {component}=setup();component.selected.set({id:'test',scenario:'balance',source:'FRESH_LIVE',status:'PASSED',durationMs:2000,requests:[],assertions:[],details:{distribution:{'18081':3,'18082':5}}});expect(component.distribution()).toEqual([{port:'18081',count:3},{port:'18082',count:5}]);expect(component.width(3)).toBe(60);component.ngOnDestroy();});
 it('retries only a transient execution read and never resubmits the experiment',async()=>{
  const run=vi.fn().mockReturnValueOnce(throwError(()=>new HttpErrorResponse({status:503}))).mockReturnValue(of({id:'existing',scenario:'database',status:'RUNNING',source:'FRESH_LIVE',durationMs:20,requests:[],assertions:[]}));
  const {component,api}=setup({run});component.running.set(true);
  await (component as unknown as {update(id:string):Promise<void>}).update('existing');
  expect(component.running()).toBe(true);expect(component.error()).toContain('Retrying the read only');expect(api.execute).not.toHaveBeenCalled();
  await (component as unknown as {update(id:string):Promise<void>}).update('existing');expect(component.error()).toBe('');expect(component.selected()?.id).toBe('existing');component.ngOnDestroy();
 });

});
