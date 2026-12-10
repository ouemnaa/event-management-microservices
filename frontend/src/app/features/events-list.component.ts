import { businessToday, eventStatus } from '../core/event-status';
import { IconComponent } from '../core/icon.component';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { RouterLink } from '@angular/router';
import { FormsModule } from '@angular/forms';
import { DecimalPipe } from '@angular/common';
import { EventsApiService } from '../core/events-api.service';
import { apiErrorMessage } from '../core/api-error';
import { EventStats } from '../core/models';

type FilterMode = 'all' | 'upcoming' | 'ongoing' | 'past';

@Component({
  selector: 'app-events-list',
  standalone: true,
  imports: [IconComponent, RouterLink, FormsModule, DecimalPipe],
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <div class="events-list-page">
      <!-- Header -->
      <div class="page-header">
        <div>
          <span class="eyebrow">PLAN. ORGANIZE. CONNECT.</span><h1>Events</h1>
          <p class="subtitle">{{ filteredEvents().length }} event{{ filteredEvents().length !== 1 ? 's' : '' }} found</p>
        </div>
        <a class="primary" routerLink="/events/new"><app-icon name="plus" />Create event</a>
      </div>
      <!-- Toolbar -->
      <div class="toolbar">
        <div class="search-box">
          <span class="search-icon"><app-icon name="search" /></span>
          <input
            id="events-search"
            type="search"
            placeholder="Search events…"
            [(ngModel)]="searchQuery"
            (ngModelChange)="onSearch()"
            class="search-input"
            aria-label="Search events"
          />
          @if (searchQuery()) {
            <button class="search-clear" (click)="clearSearch()" aria-label="Clear search">✕</button>
          }
        </div>
        <select class="sort-select" aria-label="Sort events" [(ngModel)]="sortOrder"><option value="date">Start date: earliest first</option><option value="latest">Start date: latest first</option><option value="name">Name: A to Z</option></select>
        <div class="filter-tabs" role="group" aria-label="Event filter">
          @for (tab of filterTabs; track tab.value) {
            <button
              [class.active]="filterMode() === tab.value" [attr.aria-pressed]="filterMode() === tab.value"
              (click)="setFilter(tab.value)"
              class="filter-tab"
            >{{ tab.label }}</button>
          }
        </div>
      </div>

      <!-- Error -->
      @if (error()) {
        <div class="alert alert-error" role="alert">
          <span><app-icon name="alert" /> {{ error() }}</span>
          <button class="btn-retry" (click)="load()">Retry</button>
        </div>
      }

      <!-- Skeletons -->
      @if (loading()) {
        <div class="events-grid">
          @for (_ of skeletons; track $index) {
            <div class="event-card skeleton"></div>
          }
        </div>
      }

      <!-- Event cards -->
      @if (!loading() && filteredEvents().length > 0) {
        <div class="events-grid">
          @for (ev of filteredEvents(); track ev.idEvent) {
            <a [routerLink]="['/events', ev.idEvent]" class="event-card">
              <div class="card-header">
                <div class="event-id">Event #{{ ev.idEvent }}</div>
                <span class="status-badge" [class.status-upcoming]="status(ev)==='Upcoming'" [class.status-ongoing]="status(ev)==='Ongoing'">{{status(ev)}}</span>
              </div>

              <h3 class="event-title">{{ ev.description }}</h3>

              <div class="event-dates">
                <span class="date-range">
                  <app-icon name="calendar" /> <strong>{{ ev.dateDebut }}</strong> → <strong>{{ ev.dateFin }}</strong>
                </span>
                <span class="duration-badge">{{ ev.dureeJours }}d</span>
              </div>

              <div class="divider"></div>

              <div class="stats-grid">
                <div class="stat-box">
                  <div class="stat-icon"><app-icon name="people" /></div>
                  <div class="stat-val">{{ ev.nbParticipants }}</div>
                  <div class="stat-lbl">Participants</div>
                </div>
                <div class="stat-box">
                  <div class="stat-icon"><app-icon name="box" /></div>
                  <div class="stat-val">{{ ev.nbLogisticsReservees }}<span class="stat-denom">/{{ ev.nbLogistics }}</span></div>
                  <div class="stat-lbl">Reserved</div>
                </div>
                <div class="stat-box">
                  <div class="stat-icon"><app-icon name="wallet" /></div>
                  <div class="stat-val">{{ ev.coutLogistiqueReservee | number:'1.2-2' }}</div>
                  <div class="stat-lbl">Cost (DT)</div>
                </div>
                <div class="stat-box">
                  <div class="stat-icon"><app-icon name="star" /></div>
                  @if (ev.averageRating > 0) {
                    <div class="stat-val">{{ ev.averageRating | number:'1.1-1' }}</div>
                  } @else {
                    <div class="stat-val stat-none">—</div>
                  }
                  <div class="stat-lbl">Rating</div>
                </div>
              </div>

              <div class="card-footer">
                <span class="view-link">View details →</span>
              </div>
            </a>
          }
        </div>
      }

      <!-- Empty -->
      @if (!loading() && !error() && filteredEvents().length === 0) {
        <div class="empty-state">
          <div class="empty-icon"><app-icon name="search" /></div>
          <p>
            @if (searchQuery()) {
              No events match "<strong>{{ searchQuery() }}</strong>"
            } @else {
              No events in this category.
            }
          </p>
          @if (searchQuery()) {
            <button class="btn-clear" (click)="clearSearch()">Clear search</button>
          }
        </div>
      }
    </div>
  `,
  styles: [],
})
export class EventsListComponent implements OnInit {
  readonly loading = signal(true);
  readonly error = signal<string | null>(null);
  readonly allEvents = signal<EventStats[]>([]);
  readonly searchQuery = signal('');
  readonly filterMode = signal<FilterMode>('all');
  readonly sortOrder = signal('date');
  status = eventStatus;
  readonly skeletons = [1, 2, 3, 4, 5, 6];

  readonly filterTabs: { label: string; value: FilterMode }[] = [
    { label: 'All', value: 'all' },
    { label: 'Upcoming', value: 'upcoming' },
    { label: 'Ongoing', value: 'ongoing' },
    { label: 'Completed', value: 'past' },
  ];

  readonly filteredEvents = computed<EventStats[]>(() => {
    const q = this.searchQuery().toLowerCase().trim();
    const mode = this.filterMode();
    const today = businessToday();

    return this.allEvents().filter(ev => {
      const matchesSearch = !q || ev.description.toLowerCase().includes(q);
      const upcoming = ev.dateDebut >= today;
      const matchesFilter =
        mode === 'all' ||
        (mode === 'upcoming' && upcoming) ||
        (mode === 'ongoing' && ev.dateDebut < today && ev.dateFin >= today) ||
        (mode === 'past' && ev.dateFin < today);
      return matchesSearch && matchesFilter;
    }).sort((a, b) => this.sortOrder() === 'name' ? a.description.localeCompare(b.description) : this.sortOrder() === 'latest' ? b.dateDebut.localeCompare(a.dateDebut) : a.dateDebut.localeCompare(b.dateDebut));
  });

  private readonly eventsApi = inject(EventsApiService);

  ngOnInit(): void {
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    this.allEvents.set([]);
    this.eventsApi.getEvents().subscribe({
      next: events => {
        this.allEvents.set(events);
        this.loading.set(false);
      },
      error: (err: unknown) => {
        this.error.set(apiErrorMessage(err, 'Failed to load events.'));
        this.loading.set(false);
      },
    });
  }

  onSearch(): void {
    // searchQuery signal is already updated by [(ngModel)]
  }

  clearSearch(): void {
    this.searchQuery.set('');
  }

  setFilter(mode: FilterMode): void {
    this.filterMode.set(mode);
  }

  isUpcoming(ev: EventStats): boolean {
    const today = businessToday();
    return ev.dateDebut >= today;
  }
}
