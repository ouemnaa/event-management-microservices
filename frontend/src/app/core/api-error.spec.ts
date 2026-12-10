import { HttpErrorResponse } from '@angular/common/http';
import { apiErrorMessage } from './api-error';
describe('Distributed error presentation', () => {
  it('explains rate limiting without silently retrying writes', () => { expect(apiErrorMessage(new HttpErrorResponse({ status: 429 }), 'Failed')).toContain('Wait a moment'); });
  it('warns about uncertain write outcomes after timeout', () => { expect(apiErrorMessage(new HttpErrorResponse({ status: 504 }), 'Failed')).toContain('check the record before retrying'); });
  it('preserves actual business validation details', () => { expect(apiErrorMessage(new HttpErrorResponse({ status: 409, error: { message: 'Resource already assigned' } }), 'Failed')).toBe('Resource already assigned'); });
  it('preserves bounded projection polling errors', () => { expect(apiErrorMessage(new Error('Projection pending'), 'Failed')).toBe('Projection pending'); });
  it('explains unavailable dependencies without inventing data', () => { expect(apiErrorMessage(new HttpErrorResponse({ status: 503 }), 'Failed')).toContain('No substitute data'); });
});
