import { TestBed } from '@angular/core/testing';
import { provideHttpClient, withInterceptors } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { HttpClient } from '@angular/common/http';
import { GatewayAuthService, gatewayAuthentication } from './gateway-auth.service';
describe('Gateway authentication boundary',()=>{
 let auth:GatewayAuthService,http:HttpTestingController,client:HttpClient;
 beforeEach(()=>{TestBed.configureTestingModule({providers:[provideHttpClient(withInterceptors([gatewayAuthentication])),provideHttpClientTesting()]});auth=TestBed.inject(GatewayAuthService);http=TestBed.inject(HttpTestingController);client=TestBed.inject(HttpClient);});
 afterEach(()=>http.verify());
 async function login(){const pending=auth.signIn('fixture-user','fixture-secret');const r=http.expectOne('/api/auth/session');expect(r.request.headers.get('Authorization')).toMatch(/^Basic /);r.flush({username:'fixture-user',csrfToken:'masked-csrf'});await pending;}
 it('authenticates before attaching in-memory Basic and CSRF to writes',async()=>{await login();client.post('/api/api/v1/participants',{}).subscribe();const r=http.expectOne('/api/api/v1/participants');expect(r.request.headers.get('Authorization')).toMatch(/^Basic /);expect(r.request.headers.get('X-XSRF-TOKEN')).toBe('masked-csrf');r.flush({});});
 it('never sends credentials to a third-party or a misleading prefix',async()=>{await login();for(const url of ['https://untrusted.example/api/events','/api-other/events']){client.get(url).subscribe();const r=http.expectOne(url);expect(r.request.headers.has('Authorization')).toBe(false);r.flush({});}});
 it('clears rejected credentials and never fabricates a successful session',async()=>{const pending=auth.signIn('wrong','wrong');http.expectOne('/api/auth/session').flush({}, {status:401,statusText:'Unauthorized'});await pending;expect(auth.authenticated()).toBe(false);expect(auth.error()).toContain('incorrect');});
 it('signs out on a rejected business request',async()=>{await login();client.get('/api/api/v1/events').subscribe({error:()=>{}});http.expectOne('/api/api/v1/events').flush({}, {status:401,statusText:'Unauthorized'});expect(auth.authenticated()).toBe(false);expect(auth.headers(true)).toEqual({});});
 it('sign-out clears credentials without writing browser storage',async()=>{const local=vi.spyOn(Storage.prototype,'setItem');await login();auth.signOut();expect(auth.headers(true)).toEqual({});expect(local).not.toHaveBeenCalled();local.mockRestore();});
 it('never resubmits a rejected write and requires a fresh CSRF handshake',async()=>{await login();client.post('/api/api/v1/events/cqrs/commands',{}).subscribe({error:()=>{}});http.expectOne('/api/api/v1/events/cqrs/commands').flush({}, {status:403,statusText:'Forbidden'});expect(auth.authenticated()).toBe(false);expect(auth.error()).toContain('write was not retried');});
});
