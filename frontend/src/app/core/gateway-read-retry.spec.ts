import { TestBed } from '@angular/core/testing';
import { HttpClient, provideHttpClient, withInterceptors } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { gatewayReadRetry } from './gateway-read-retry';
describe('Gateway read rate-limit handling',()=>{
 let http:HttpTestingController;let client:HttpClient;
 beforeEach(()=>{TestBed.configureTestingModule({providers:[provideHttpClient(withInterceptors([gatewayReadRetry])),provideHttpClientTesting()]});client=TestBed.inject(HttpClient);http=TestBed.inject(HttpTestingController);});
 afterEach(()=>{http.verify();vi.useRealTimers();});
 it('waits for a new quota window and stops after three GET attempts',async()=>{vi.useFakeTimers();let status=0;client.get('/api/test').subscribe({error:e=>status=e.status});for(let i=0;i<3;i++){http.expectOne('/api/test').flush({}, {status:429,statusText:'Limited'});if(i<2)await vi.advanceTimersByTimeAsync(1100);}expect(status).toBe(429);http.expectNone('/api/test');});
 it('never retries a rate-limited write',()=>{let status=0;client.post('/api/test',{}).subscribe({error:e=>status=e.status});http.expectOne('/api/test').flush({}, {status:429,statusText:'Limited'});expect(status).toBe(429);http.expectNone('/api/test');});
 it('surfaces unavailable dependencies without a fake successful read',()=>{let status=0;client.get('/api/test').subscribe({error:e=>status=e.status});http.expectOne('/api/test').flush({}, {status:503,statusText:'Unavailable'});expect(status).toBe(503);http.expectNone('/api/test');});
});
