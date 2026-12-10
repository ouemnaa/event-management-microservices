import { HttpErrorResponse } from '@angular/common/http';

interface ApiErrorBody {
  message?: string;
}

export function apiErrorMessage(error: unknown, fallback: string): string {
  if (error instanceof HttpErrorResponse) {
    const body = error.error as ApiErrorBody | null;
    const detail = body?.message;
    if (error.status === 429) return `Too many requests. Wait a moment before trying again.${detail ? ' ' + detail : ''}`;
    if (error.status === 504) return `A dependency timed out. Your changes may not have completed; check the record before retrying.${detail ? ' ' + detail : ''}`;
    if (detail) return detail;
    if (error.status === 503) return 'A required microservice is unavailable. No substitute data is displayed. Please retry after recovery.';
    if (error.status === 0) return 'API Gateway or a distributed dependency is unavailable. Check application status and retry.';
    return `${fallback} (HTTP ${error.status}).`;
  }
  return error instanceof Error ? error.message : fallback;
}
