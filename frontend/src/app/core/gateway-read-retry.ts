import { HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { retry, throwError, timer } from 'rxjs';
/** Only bounded read retries for the documented fixed-window dependency quota. Never retry a write. */
export const gatewayReadRetry: HttpInterceptorFn = (request,next) => {
 const response=next(request);
 return request.method==='GET' ? response.pipe(retry({count:2,delay:error=>error instanceof HttpErrorResponse&&error.status===429?timer(1100):throwError(()=>error)})) : response;
};
