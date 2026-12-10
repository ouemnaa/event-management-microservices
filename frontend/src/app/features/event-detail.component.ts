import { ConfirmationService } from '../core/confirmation.service';
import { businessToday, eventStatus } from '../core/event-status';
import { IconComponent } from '../core/icon.component';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  inject,
  signal,
} from '@angular/core';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { FormsModule } from '@angular/forms';
import { DecimalPipe, DatePipe } from '@angular/common';
import { forkJoin } from 'rxjs';
import { EventsApiService } from '../core/events-api.service';
import { FeedbackApiService } from '../core/feedback-api.service';
import { EventWorkspaceComponent } from './event-workspace.component';
import { DistributedEventsService } from '../core/distributed-events.service';
import { apiErrorMessage } from '../core/api-error';
import {
  EventStats,
  Feedback,
  FeedbackAverage,
  Participant,
  TACHE_LABELS,
  Tache,
} from '../core/models';

const TACHE_COLORS: Record<string, string> = {
  INVITE: '#0ea5e9',
  ORGANISATEUR: '#8b5cf6',
  SERVEUR: '#f59e0b',
  ANIMATEUR: '#10b981',
};

@Component({
  selector: 'app-event-detail',
  standalone: true,
  imports: [IconComponent, EventWorkspaceComponent, RouterLink, FormsModule, DecimalPipe, DatePipe],
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <div class="event-detail-page">
      <!-- Back -->
      <a routerLink="/events" class="back-link">← Back to events</a>

      <!-- Error -->
      @if (error()) {
        <div class="alert alert-error" role="alert">
          <span><app-icon name="alert" /> {{ error() }}</span>
          <button class="btn-retry" (click)="load()">Retry</button>
        </div>
      }

      <!-- Loading -->
      @if (loading()) {
        <div class="loading-block">
          <div class="skeleton-header"></div>
          <div class="skeleton-grid">
            @for (_ of [1,2,3,4]; track $index) {
              <div class="skeleton-card"></div>
            }
          </div>
          <div class="skeleton-section"></div>
        </div>
      }

      <!-- Content -->
      @if (!loading() && event()) {
        <!-- Hero -->
        <div class="event-hero">
          <div class="hero-left">
            <div class="hero-eyebrow">Event #{{ event()!.idEvent }}</div>
            <h1 class="hero-title">{{ event()!.description }}</h1>
            <div class="hero-dates">
              <span class="hero-date-item">
                <app-icon name="calendar" /> <strong>{{ event()!.dateDebut }}</strong> – <strong>{{ event()!.dateFin }}</strong>
              </span>
              <span class="duration-pill">{{ event()!.dureeJours }} day{{ event()!.dureeJours !== 1 ? 's' : '' }}</span>
              <span class="status-pill" [class.status-upcoming]="status(event()!)==='Upcoming'" [class.status-ongoing]="status(event()!)==='Ongoing'">{{status(event()!)}}</span>
            </div>
          </div>
          @if (average()) {
            <div class="rating-hero">
              <div class="rating-stars">{{ starString(average()!.averageRating) }}</div>
              <div class="rating-value">{{ average()!.totalFeedbacks ? (average()!.averageRating | number:'1.1-1') : "—" }}</div>
              <div class="rating-count">{{ average()!.totalFeedbacks }} review{{ average()!.totalFeedbacks !== 1 ? 's' : '' }}</div>
            </div>
          }
        </div>

        <!-- Stats row -->
        <div class="stats-row">
          <div class="stat-card">
            <div class="stat-icon"><app-icon name="people" /></div>
            <div class="stat-value">{{ event()!.nbParticipants }}</div>
            <div class="stat-label">Participants</div>
          </div>
          <div class="stat-card">
            <div class="stat-icon"><app-icon name="box" /></div>
            <div class="stat-value">{{ event()!.nbLogisticsReservees }}<span class="stat-denom">/{{ event()!.nbLogistics }}</span></div>
            <div class="stat-label">Reserved</div>
          </div>
          <div class="stat-card">
            <div class="stat-icon"><app-icon name="wallet" /></div>
            <div class="stat-value">{{ event()!.coutLogistiqueReservee | number:'1.2-2' }}</div>
            <div class="stat-label">Cost (DT)</div>
          </div>
          <div class="stat-card">
            <div class="stat-icon"><app-icon name="star" /></div>
            @if (event()!.averageRating > 0) {
              <div class="stat-value">{{ event()!.averageRating | number:'1.1-1' }}</div>
            } @else {
              <div class="stat-value stat-none">—</div>
            }
            <div class="stat-label">Avg Rating</div>
          </div>
        </div>

        <!-- Participants by task -->
        @if (taskBreakdown().length > 0) {
          <div class="section-card">
            <h2 class="section-title">Participants by Role</h2>
            <div class="task-chips">
              @for (item of taskBreakdown(); track item.label) {
                <div class="task-chip" [style.--chip-color]="item.color">
                  <span class="task-chip-count">{{ item.count }}</span>
                  <span class="task-chip-label">{{ item.label }}</span>
                </div>
              }
            </div>
          </div>
        }

        <app-event-workspace [eventId]="event()!.idEvent" (changed)="load(); loadParticipants()" />
        <!-- Feedback Section -->
        <div class="section-card">
          <div class="feedback-header">
            <h2 class="section-title">Feedback</h2>
            @if (average() && average()!.totalFeedbacks > 0) {
              <span class="feedback-count-badge">{{ average()!.totalFeedbacks }} review{{ average()!.totalFeedbacks !== 1 ? 's' : '' }}</span>
            }
          </div>

          @if (feedbackError()) {
            <div class="alert alert-error" role="alert"><app-icon name="alert" /> {{ feedbackError() }}</div>
          }

          <!-- Feedback list -->
          @if (feedbacks().length > 0) {
            <div class="feedback-list">
              @for (fb of feedbacks(); track fb.id) {
                <div class="feedback-item">
                  <div class="fb-header">
                    <div class="fb-stars">{{ starString(fb.note) }}</div>
                    <span class="fb-note">{{ fb.note }}/5</span>
                    <span class="fb-participant">Participant #{{ fb.participantId }}</span>
                    <span class="fb-date">{{ fb.date | date:'dd MMM yyyy' }}</span>
                    <button
                      class="fb-delete"
                      (click)="deleteFeedback(fb.id)"
                      aria-label="Delete feedback"
                      title="Delete this feedback"
                    ><app-icon name="archive" /></button>
                  </div>
                  @if (fb.commentaire) {
                    <p class="fb-comment">"{{ fb.commentaire }}"</p>
                  }
                </div>
              }
            </div>
          } @else if (!feedbackLoading()) {
            <div class="feedback-empty"><app-icon name="star" /> No feedback yet for this event.</div>
          }

          @if (feedbackLoading()) {
            <div class="feedback-skeleton"></div>
          }
        </div>

        <!-- Submit Feedback -->
        <div class="section-card">
          <h2 class="section-title">Submit Feedback</h2>

          <!-- Event not finished yet — backend blocks feedback until dateFin has passed -->
          @if (isUpcoming()) {
            <div class="alert alert-warning" role="note">
              <app-icon name="calendar" /> Feedback can only be submitted after the event ends
              (<strong>{{ event()!.dateFin }}</strong>).
            </div>
          }

          @if (!isUpcoming()) {

            @if (submitSuccess()) {
              <div class="alert alert-success" role="status">
                <app-icon name="check" /> Feedback submitted successfully!
                <button class="btn-dismiss" (click)="dismissSuccess()"><app-icon name="close" /></button>
              </div>
            }

            @if (submitError()) {
              <div class="alert alert-error" role="alert">
                <app-icon name="alert" /> {{ submitError() }}
                <button class="btn-dismiss" (click)="dismissError()"><app-icon name="close" /></button>
              </div>
            }

            <form class="feedback-form" (ngSubmit)="submitFeedback()" #feedbackForm="ngForm">
              <!-- Participant selection — only participants assigned to THIS event -->
              <div class="form-row">
                <label class="form-label" for="participant-select">Participant</label>
                @if (participantsLoading()) {
                  <div class="select-skeleton"></div>
                } @else if (eligibleParticipants().length > 0) {
                  <select
                    id="participant-select"
                    class="form-select"
                    [(ngModel)]="selectedParticipantId"
                    name="participantId"
                    required
                  >
                    <option [ngValue]="null" disabled>— Select a participant —</option>
                    @for (p of eligibleParticipants(); track p.idPart) {
                      <option [ngValue]="p.idPart">
                        #{{ p.idPart }} · {{ p.prenom }} {{ p.nom }} ({{ tacheLabel(p.tache) }})
                      </option>
                    }
                  </select>
                  @if (alreadyReviewedCount() > 0) {
                    <div class="form-hint">{{ alreadyReviewedCount() }} participant(s) already reviewed — hidden from list.</div>
                  }
                } @else if (participants().length > 0) {
                  <div class="alert alert-info">
                    <app-icon name="check" /> All participants for this event have already submitted feedback.
                  </div>
                } @else {
                  <div class="participants-empty">
                    No participants are registered for this event.
                  </div>
                }
              </div>

              <!-- Star rating -->
              <div class="form-row">
                <label class="form-label">Rating</label>
                <div class="star-picker" role="radiogroup" aria-label="Rating">
                  @for (star of [1,2,3,4,5]; track star) {
                    <button
                      type="button"
                      class="star-btn"
                      [class.active]="formNote >= star"
                      (click)="formNote = star"
                      (mouseenter)="hoverNote = star"
                      (mouseleave)="hoverNote = 0"
                      [attr.aria-label]="'Rate ' + star + ' out of 5'"
                    >{{ (hoverNote || formNote) >= star ? '★' : '☆' }}</button>
                  }
                  @if (formNote > 0) {
                    <span class="star-label">{{ formNote }}/5</span>
                  }
                </div>
              </div>

              <!-- Comment -->
              <div class="form-row">
                <label class="form-label" for="comment-input">Comment <span class="optional">(optional)</span></label>
                <textarea
                  id="comment-input"
                  class="form-textarea"
                  [(ngModel)]="formComment"
                  name="commentaire"
                  placeholder="Share your experience…"
                  rows="3"
                  maxlength="500"
                ></textarea>
                <div class="char-count">{{ formComment.length }}/500</div>
              </div>

              <div class="form-actions">
                <button
                  type="submit"
                  class="btn-submit"
                  [disabled]="submitting() || formNote === 0 || selectedParticipantId === null || eligibleParticipants().length === 0"
                >
                  @if (submitting()) {
                    <span class="spinner"></span> Submitting…
                  } @else {
                    Submit Feedback
                  }
                </button>
              </div>
            </form>

          }
        </div>
      }
    </div>
  `,
  styles: [],
})
export class EventDetailComponent implements OnInit {
  private readonly confirmation = inject(ConfirmationService);
  status = eventStatus;
  readonly loading = signal(true);
  readonly error = signal<string | null>(null);
  readonly event = signal<EventStats | null>(null);
  readonly feedbacks = signal<Feedback[]>([]);
  readonly average = signal<FeedbackAverage | null>(null);
  readonly feedbackLoading = signal(false);
  readonly feedbackError = signal<string | null>(null);
  /** All participants from the backend — full list used to filter. */
  readonly participants = signal<Participant[]>([]);
  readonly participantsLoading = signal(false);
  readonly submitting = signal(false);
  readonly submitSuccess = signal(false);
  readonly submitError = signal<string | null>(null);
  readonly taskBreakdown = signal<{ label: string; count: number; color: string }[]>([]);

  /**
   * Participants assigned to THIS event who haven't yet submitted feedback.
   * Backend validates both conditions — we check them client-side first so the
   * user never sees the "Participant is not associated with this event" error.
   */
  readonly eligibleParticipants = signal<Participant[]>([]);
  readonly alreadyReviewedCount = signal(0);

  selectedParticipantId: number | null = null;
  formNote = 0;
  hoverNote = 0;
  formComment = '';

  private eventId = 0;

  private readonly route = inject(ActivatedRoute);
  private readonly eventsApi = inject(EventsApiService);
  private readonly feedbackApi = inject(FeedbackApiService);
  private readonly distributed = inject(DistributedEventsService);

  ngOnInit(): void {
    this.eventId = Number(this.route.snapshot.paramMap.get('id'));
    this.load();
    this.loadParticipants();
  }

  load(): void {
    this.loading.set(true);
    this.error.set(null);
    this.event.set(null);
    forkJoin({
      event: this.eventsApi.getEvent(this.eventId),
      feedbacks: this.feedbackApi.getForEvent(this.eventId),
    }).subscribe({
      next: ({ event, feedbacks }) => {
        this.event.set(event);
        this.feedbacks.set(feedbacks);
        this.average.set({ eventId: event.idEvent, averageRating: event.averageRating, totalFeedbacks: event.nbFeedbacks ?? feedbacks.length });
        this.buildTaskBreakdown(event);
        this.updateEligible(this.participants(), feedbacks);
        this.loading.set(false);
      },
      error: (err: unknown) => {
        this.error.set(apiErrorMessage(err, 'Failed to load event details.'));
        this.loading.set(false);
      },
    });
  }

  loadParticipants(): void {
    this.feedbackError.set(null);
    this.participantsLoading.set(true);
    this.distributed.participants(this.eventId).subscribe({
      next: ps => {
        this.participants.set(ps);
        this.updateEligible(ps, this.feedbacks());
        this.participantsLoading.set(false);
      },
      error: (err: unknown) => {
        this.feedbackError.set(apiErrorMessage(err, 'Registered participants unavailable.'));
        this.participantsLoading.set(false);
      },
    });
  }

  /**
   * Recompute eligible participants: assigned to this event AND not yet reviewed.
   * Called whenever participants or feedbacks change.
   */
  private updateEligible(eventParticipants: Participant[], currentFeedbacks: Feedback[]): void {
    const reviewedIds = new Set(currentFeedbacks.map(f => f.participantId));
    const eligible = eventParticipants.filter(p => !reviewedIds.has(p.idPart));
    const alreadyReviewed = eventParticipants.length - eligible.length;
    this.eligibleParticipants.set(eligible);
    this.alreadyReviewedCount.set(alreadyReviewed);
    // Clear selection if the chosen participant is no longer eligible
    if (this.selectedParticipantId !== null && !eligible.some(p => p.idPart === this.selectedParticipantId)) {
      this.selectedParticipantId = null;
    }
  }

  submitFeedback(): void {
    if (!Number.isInteger(this.formNote) || this.formNote < 1 || this.formNote > 5 || this.selectedParticipantId === null) { this.submitError.set('Choose a registered participant and an integer rating from 1 to 5.'); return; }
    this.submitting.set(true);
    this.submitError.set(null);
    this.submitSuccess.set(false);

    this.feedbackApi
      .create(this.eventId, this.selectedParticipantId, {
        note: this.formNote,
        commentaire: this.formComment.trim() || undefined,
      })
      .subscribe({
        next: fb => {
          const updated = [fb, ...this.feedbacks()];
          this.feedbacks.set(updated);
          this.formNote = 0;
          this.hoverNote = 0;
          this.formComment = '';
          this.selectedParticipantId = null;
          this.submitSuccess.set(true);
          this.submitting.set(false);
          // Re-filter eligible list so the reviewer disappears from the dropdown
          const eventParts = this.participants();
          this.updateEligible(eventParts, updated);
          // Refresh average
          this.load();
        },
        error: (err: unknown) => {
          const msg = apiErrorMessage(err, 'Failed to submit feedback.');
          // Surface a clearer message for the most common backend errors
          const friendly = msg.includes('not associated')
            ? 'This participant is not registered for this event.'
            : msg.includes('already reviewed') || msg.includes('Conflict')
              ? 'This participant already submitted feedback for this event.'
              : msg;
          this.submitError.set(friendly);
          this.submitting.set(false);
        },
      });
  }

  async deleteFeedback(id: number): Promise<void> {
    if (!await this.confirmation.confirm('Delete this feedback permanently? This action cannot be undone.', 'Delete feedback')) return;
    this.feedbackApi.delete(id).subscribe({
      next: () => {
        const updated = this.feedbacks().filter(f => f.id !== id);
        this.feedbacks.set(updated);
        // Restore deleted reviewer to eligible list
        const eventParts = this.participants();
        this.updateEligible(eventParts, updated);
        this.load();
      },
      error: (err: unknown) => {
        this.feedbackError.set(apiErrorMessage(err, 'Failed to delete feedback.'));
      },
    });
  }

  dismissSuccess(): void { this.submitSuccess.set(false); }
  dismissError(): void { this.submitError.set(null); }

  isUpcoming(): boolean {
    const ev = this.event();
    if (!ev) return false;
    return ev.dateFin >= businessToday();
  }

  starString(rating: number): string {
    const full = Math.round(rating);
    return '★'.repeat(Math.max(0, full)) + '☆'.repeat(Math.max(0, 5 - full));
  }

  tacheLabel(t: string): string {
    return TACHE_LABELS[t as Tache] ?? t;
  }

  private buildTaskBreakdown(ev: EventStats): void {
    const tasks = ev.participantsParTache ?? {};
    const items = (Object.entries(tasks) as [string, number][]).map(([key, count]) => ({
      label: TACHE_LABELS[key as Tache] ?? key,
      count: count ?? 0,
      color: TACHE_COLORS[key] ?? '#94a3b8',
    }));
    this.taskBreakdown.set(items);
  }
}
