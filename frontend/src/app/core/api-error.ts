import { HttpErrorResponse } from '@angular/common/http';

interface ApiErrorBody {
  message?: string;
}

export function apiErrorMessage(error: unknown, fallback: string): string {
  if (error instanceof HttpErrorResponse) {
    const body = error.error as ApiErrorBody | null;
    if (body?.message) return body.message;
    if (error.status === 0) return 'API Gateway or a distributed dependency is unavailable. Check application status and retry.';
    return `${fallback} (HTTP ${error.status}).`;
  }
  return fallback;
}
