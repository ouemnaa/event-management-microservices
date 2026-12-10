import { TestBed } from '@angular/core/testing';
import { HttpErrorResponse } from '@angular/common/http';
import { of, throwError } from 'rxjs';
import { Logistics } from './logistics';
import { LogisticsService } from '../../core/services/logistics';
describe('Resource form and unavailable states', () => {
  const setup = () => { const api = { getAll: vi.fn(() => of([])), add: vi.fn(), update: vi.fn() }; TestBed.configureTestingModule({ providers: [{ provide: LogisticsService, useValue: api }] }); return { api, component: TestBed.createComponent(Logistics).componentInstance }; };
  it('rejects fractional quantities before a write', () => { const { api, component } = setup(); component.form = { description: 'Chairs', quantite: 1.5, prixUnit: 12.75, reserve: false }; component.save(); expect(api.add).not.toHaveBeenCalled(); expect(component.error).toContain('integer quantity'); });
  it('rejects prices with more precision than the backend contract', () => { const { api, component } = setup(); component.form = { description: 'Chairs', quantite: 2, prixUnit: 12.755, reserve: false }; component.save(); expect(api.add).not.toHaveBeenCalled(); });
  it('unlocks saving and preserves backend rejection inside the form', () => { const { api, component } = setup(); api.add.mockReturnValue(throwError(() => new HttpErrorResponse({ status: 409, error: { message: 'Resource conflict' } }))); component.showForm = true; component.form = { description: 'Chairs', quantite: 2, prixUnit: 12.75, reserve: false }; component.save(); expect(component.saving).toBe(false); expect(component.showForm).toBe(true); expect(component.error).toBe('Resource conflict'); });
  it('prevents duplicate submissions while a write is pending', () => { const { api, component } = setup(); component.saving = true; component.save(); expect(api.add).not.toHaveBeenCalled(); });
  it('removes stale resources when loading fails', () => { const { api, component } = setup(); api.getAll.mockReturnValue(throwError(() => new HttpErrorResponse({ status: 503 }))); component.logistics = [{ description: 'Old', quantite: 1, prixUnit: 10, reserve: true }]; component.loadLogistics(); expect(component.logistics).toEqual([]); expect(component.loading).toBe(false); expect(component.error).toContain('microservice is unavailable'); });
});
