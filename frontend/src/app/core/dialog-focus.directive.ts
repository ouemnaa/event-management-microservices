import { AfterViewInit, Directive, ElementRef, HostListener, OnDestroy, inject } from '@angular/core';

/** Keep keyboard navigation inside an open modal and restore its trigger on close. */
@Directive({ selector: '[appDialogFocus]', standalone: true })
export class DialogFocusDirective implements AfterViewInit, OnDestroy {
  private element = inject<ElementRef<HTMLElement>>(ElementRef);
  private previous = document.activeElement as HTMLElement | null;
  private focusable() { return Array.from(this.element.nativeElement.querySelectorAll<HTMLElement>('button:not(:disabled),input:not(:disabled),select:not(:disabled),textarea:not(:disabled),a[href],[tabindex="0"]')).filter(e => e.offsetParent !== null); }
  ngAfterViewInit() { queueMicrotask(() => this.focusable()[0]?.focus()); }
  @HostListener('keydown', ['$event']) trap(event: KeyboardEvent) {
    if (event.key !== 'Tab') return;
    const items = this.focusable(), first = items[0], last = items.at(-1);
    if (!first) { event.preventDefault(); return; }
    if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last?.focus(); }
    else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
  }
  ngOnDestroy() { if (this.previous?.isConnected) this.previous.focus(); }
}
