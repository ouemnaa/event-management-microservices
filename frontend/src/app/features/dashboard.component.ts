import { businessToday, eventStatus } from '../core/event-status';
import { IconComponent } from '../core/icon.component';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  inject,
  signal,
} from '@angular/core';
import { RouterLink } from '@angular/router';
import { DecimalPipe } from '@angular/common';
import { forkJoin } from 'rxjs';
import { EventsApiService } from '../core/events-api.service';
import { apiErrorMessage } from '../core/api-error';
import { EventStats, GlobalStats, TACHE_LABELS, Tache } from '../core/models';

interface TaskItem {
  label: string;
  count: number;
  pct: number;
  color: string;
}

const TASK_COLORS: Record<string, string> = {
  INVITE: '#0ea5e9',
  ORGANISATEUR: '#8b5cf6',
  SERVEUR: '#f59e0b',
  ANIMATEUR: '#10b981',
};

@Component({
  selector: 'app-dashboard',
  standalone: true,
  imports: [IconComponent, RouterLink, DecimalPipe],
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './dashboard.component.html',

  styles: [],
})
export class DashboardComponent implements OnInit {
  readonly loading = signal(true);
  readonly error = signal<string | null>(null);
  readonly summary = signal<GlobalStats | null>(null);
  readonly events = signal<EventStats[]>([]);
  readonly taskBreakdown = signal<TaskItem[]>([]);
  readonly skeletons = [1, 2, 3, 4, 5];

  private readonly eventsApi = inject(EventsApiService);

  ngOnInit(): void {
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    this.summary.set(null);
    this.events.set([]);

    forkJoin({
      summary: this.eventsApi.getSummary(),
      events: this.eventsApi.getEvents(),
    }).subscribe({
      next: ({ summary, events }) => {
        this.summary.set(summary);
        this.events.set(events);
        this.buildBreakdown(summary);
        this.loading.set(false);
      },
      error: (err: unknown) => {
        this.error.set(apiErrorMessage(err, 'Failed to load dashboard data.'));
        this.loading.set(false);
      },
    });
  }

  status = eventStatus;
  upcomingEvents(): EventStats[] { return this.events().filter(e => e.dateDebut >= businessToday()).sort((a, b) => a.dateDebut.localeCompare(b.dateDebut)).slice(0, 5); }
  completedCount(): number { return this.events().filter(e => e.dateFin < businessToday()).length; }
  overallRating(): number { const count = this.events().reduce((n, e) => n + (e.nbFeedbacks ?? 0), 0); return count ? this.events().reduce((n, e) => n + e.averageRating * (e.nbFeedbacks ?? 0), 0) / count : 0; }
  private buildBreakdown(summary: GlobalStats): void {
    const tasks = summary.participantsParTache ?? {};
    const total = (Object.values(tasks) as number[]).reduce((a, b) => a + (b ?? 0), 0) || 1;
    const items: TaskItem[] = (Object.entries(tasks) as [Tache, number][]).map(
      ([key, count]) => ({
        label: TACHE_LABELS[key] ?? key,
        count: count ?? 0,
        pct: ((count ?? 0) / total) * 100,
        color: TASK_COLORS[key] ?? '#94a3b8',
      })
    );
    this.taskBreakdown.set(items);
  }
}
