import { Injectable, signal } from '@angular/core';

@Injectable({ providedIn: 'root' })
export class ConfirmationService {
  readonly request = signal<{ message: string; action: string } | null>(null);
  private resolve: ((answer: boolean) => void) | null = null;
  confirm(message: string, action = 'Confirm'): Promise<boolean> {
    if (this.resolve) this.answer(false);
    this.request.set({ message, action });
    return new Promise(resolve => this.resolve = resolve);
  }
  answer(value: boolean) { const resolve = this.resolve; this.resolve = null; this.request.set(null); resolve?.(value); }
}
