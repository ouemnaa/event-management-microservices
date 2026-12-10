import { Component, Input } from '@angular/core';

/** Small local SVG set: no icon font, network dependency or emoji fallback. */
@Component({ selector: 'app-icon', standalone: true, template: `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path [attr.d]="paths[name] || paths['calendar']" /></svg>`, styles: [`:host{display:inline-flex;width:20px;height:20px;flex:none;vertical-align:middle}svg{width:100%;height:100%}`] })
export class IconComponent {
  @Input() name = 'calendar';
  readonly paths: Record<string, string> = {
    grid: 'M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z',
    calendar: 'M8 2v4 M16 2v4 M3 10h18 M5 4h14a2 2 0 0 1 2 2v14H3V6a2 2 0 0 1 2-2 M7 14h3 M14 14h3 M7 18h3',
    people: 'M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2 M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8 M17 4a4 4 0 0 1 0 7 M22 21v-2a4 4 0 0 0-3-3.87',
    box: 'M12 3 2 8l10 5 10-5-10-5 M2 8v11l10 5 10-5V8 M12 13v11 M7 5.5l10 5',
    arrow: 'M5 12h14 M13 6l6 6-6 6',
    plus: 'M12 5v14 M5 12h14',
    search: 'M21 21l-6-6 M17 10a7 7 0 1 0-14 0 7 7 0 0 0 14 0',
    clock: 'M12 8v5l3 2 M22 12a10 10 0 1 0-20 0 10 10 0 0 0 20 0',
    check: 'M5 12l4 4L19 6',
    wallet: 'M3 5h16v4 M3 5v15h18V9H3 M16 13h5v4h-5z',
    star: 'm12 3 2.8 5.7 6.3.9-4.55 4.45L17.6 21 12 18l-5.6 3 1.05-6.95L2.9 9.6l6.3-.9L12 3',
    refresh: 'M20 7V2l-4 4 M4 17v5l4-4 M20 7a9 9 0 0 0-15-2 M4 17a9 9 0 0 0 15 2',
    history: 'M3 11a9 9 0 1 1 2 7 M3 4v7h7 M12 7v5l3 2',
    edit: 'm16 3 5 5-12 12-6 1 1-6L16 3 M13 6l5 5',
    archive: 'M3 3h18v5H3z M5 8v13h14V8 M10 12h4',
    close: 'm6 6 12 12 M6 18 18 6',
    alert: 'M12 3 2 21h20L12 3 M12 9v5 M12 17v1',
    layers: 'm12 3 10 5-10 5L2 8l10-5 M2 12l10 5 10-5 M2 16l10 5 10-5'
  };
}
