import { gatewayAuthentication } from './core/gateway-auth.service';
import {
  ApplicationConfig,
  EnvironmentProviders,
  Provider,
  provideBrowserGlobalErrorListeners,
  provideZoneChangeDetection,
} from '@angular/core';
import { provideHttpClient, withInterceptors } from '@angular/common/http';
import { provideRouter } from '@angular/router';
import { API_BASE_URL } from './core/api-base-url';
import { routes } from './app.routes';
import { gatewayReadRetry } from './core/gateway-read-retry';

export function appConfig(apiBaseUrl = '/api'): ApplicationConfig {
  const providers: (Provider | EnvironmentProviders)[] = [
    provideBrowserGlobalErrorListeners(),
    provideZoneChangeDetection({ eventCoalescing: true }),
    provideHttpClient(withInterceptors([gatewayAuthentication, gatewayReadRetry])),
    provideRouter(routes),
    { provide: API_BASE_URL, useValue: apiBaseUrl },
  ];
  return { providers };
}
