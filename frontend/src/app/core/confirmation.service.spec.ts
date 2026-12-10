import { ConfirmationService } from './confirmation.service';
describe('Destructive action confirmation', () => {
  it('does not authorize an action until explicitly confirmed', async () => { const service = new ConfirmationService(); const result = service.confirm('Archive?'); expect(service.request()?.message).toBe('Archive?'); service.answer(false); expect(await result).toBe(false); expect(service.request()).toBeNull(); });
  it('resolves only the confirmed request', async () => { const service = new ConfirmationService(); const previous = service.confirm('First'); const latest = service.confirm('Second'); expect(await previous).toBe(false); service.answer(true); expect(await latest).toBe(true); });
});
