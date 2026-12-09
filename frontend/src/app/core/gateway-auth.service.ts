import { Injectable, inject, signal } from '@angular/core';
import { HttpClient, HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { API_BASE_URL } from './api-base-url';
import { catchError, firstValueFrom, throwError } from 'rxjs';

@Injectable({providedIn:'root'})
export class GatewayAuthService {
 private http=inject(HttpClient);
 private base=inject(API_BASE_URL).replace(/\/$/,'');
 private authorization='';
 private csrf='';
 readonly username=signal('');
 readonly authenticated=signal(false);
 readonly busy=signal(false);
 readonly error=signal('');
 /** Credentials/token are memory-only: never localStorage, URLs, logs or runtime configuration. */
 async signIn(username:string,password:string){
  if(this.busy())return;
  this.busy.set(true);this.error.set('');
  const bytes=new TextEncoder().encode(username+':'+password);
  const authorization='Basic '+btoa(Array.from(bytes,b=>String.fromCharCode(b)).join(''));
  try{
   const session=await firstValueFrom(this.http.get<{username:string;csrfToken:string}>(`${this.base}/auth/session`,{headers:{Authorization:authorization}}));
   this.authorization=authorization;this.csrf=session.csrfToken;this.username.set(session.username);this.authenticated.set(true);
  }catch(error){this.clear();this.error.set(error instanceof HttpErrorResponse&&error.status===401?'Username or password is incorrect.':'API Gateway is unavailable. Check application status and try again.');}
  finally{this.busy.set(false);}
 }
 headers(write:boolean):Record<string,string>{return this.authorization?{Authorization:this.authorization,...(write?{'X-XSRF-TOKEN':this.csrf}:{})}:{};}
 clear(){this.authorization='';this.csrf='';this.username.set('');this.authenticated.set(false);}
 signOut(){this.clear();this.error.set('');}
}

export const gatewayAuthentication:HttpInterceptorFn=(request,next)=>{
 const auth=inject(GatewayAuthService),base=inject(API_BASE_URL).replace(/\/$/,'');
 // Never forward credentials to arbitrary URLs or use a string-prefix origin match.
 const allowed=new URL(base,document.baseURI),target=new URL(request.url,document.baseURI);
 const business=allowed.origin===target.origin&&(target.pathname===allowed.pathname||target.pathname.startsWith(allowed.pathname+'/'));
 if(!business)return next(request);
 const login=target.pathname===allowed.pathname+'/auth/session';
 const secured=login?request:request.clone({setHeaders:auth.headers(!['GET','HEAD','OPTIONS'].includes(request.method))});
 return next(secured).pipe(catchError(error=>{
  if(error instanceof HttpErrorResponse&&[401,403].includes(error.status)&&!login){auth.clear();auth.error.set(error.status===401?'Your credentials were rejected. Sign in again to continue.':'Request rejected by Gateway permissions or CSRF protection. Sign in again; the write was not retried.');}
  return throwError(()=>error);
 }));
};
