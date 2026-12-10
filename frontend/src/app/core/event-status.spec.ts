import { eventStatus, businessToday } from './event-status';
describe('Business calendar semantics', () => {
  it('distinguishes ongoing from completed events', () => { expect(eventStatus({ dateDebut: '2026-12-01', dateFin: '2026-12-10' }, '2026-12-09')).toBe('Ongoing'); });
  it('keeps the inclusive end date ongoing', () => { expect(eventStatus({ dateDebut: '2026-12-01', dateFin: '2026-12-09' }, '2026-12-09')).toBe('Ongoing'); });
  it('matches the backend upcoming rule on the start date', () => { expect(eventStatus({ dateDebut: '2026-12-09', dateFin: '2026-12-10' }, '2026-12-09')).toBe('Upcoming'); });
  it('marks only strictly past end dates completed', () => { expect(eventStatus({ dateDebut: '2026-12-01', dateFin: '2026-12-08' }, '2026-12-09')).toBe('Completed'); });
  it('uses Tunis calendar dates around midnight', () => { vi.useFakeTimers(); try { vi.setSystemTime(new Date('2026-12-08T23:30:00Z')); expect(businessToday()).toBe('2026-12-09'); } finally { vi.useRealTimers(); } });
});
