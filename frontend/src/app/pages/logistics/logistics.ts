import { ChangeDetectorRef } from '@angular/core';
import { finalize } from 'rxjs';
import { DialogFocusDirective } from '../../core/dialog-focus.directive';
import { ConfirmationService } from '../../core/confirmation.service';
import { IconComponent } from '../../core/icon.component';
import { apiErrorMessage } from '../../core/api-error';
import { Component, OnInit, inject } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { LogisticsService } from '../../core/services/logistics';
import { Logistics as LogisticsModel } from '../../models/logistics.model';

@Component({
  selector: 'app-logistics',
  standalone: true,
  imports: [CommonModule, FormsModule, IconComponent, DialogFocusDirective],
  templateUrl: './logistics.html',
  styleUrl: './logistics.scss'
})
export class Logistics implements OnInit {
  private readonly changeDetector = inject(ChangeDetectorRef);
  private readonly confirmation = inject(ConfirmationService);
  private service = inject(LogisticsService);

  logistics: LogisticsModel[] = [];
  filteredLogistics: LogisticsModel[] = [];

  form: LogisticsModel = this.emptyForm();

  editing = false;
  showForm = false;
  reservedOnly = false;
  query = '';
  sortOrder = 'name';
  saving = false;
  loading = false;

  message = '';
  error = '';
  totalCost: number | null = null;
  selectedId: number | null = null;

  ngOnInit(): void {
    this.loadLogistics();
  }

  emptyForm(): LogisticsModel {
    return {
      description: '',
      reserve: false,
      prixUnit: 0,
      quantite: 1
    };
  }

  loadLogistics(): void {
    this.loading = true;
    this.error = '';

    this.service.getAll().pipe(finalize(() => this.changeDetector.markForCheck())).subscribe({
      next: (data) => {
        this.logistics = data;
        this.applyFilter();
        this.loading = false;
      },
      error: (err) => {
        this.error = apiErrorMessage(err, 'Resources are unavailable.');
        this.logistics = []; this.filteredLogistics = [];
        this.loading = false;
        console.error(err);
      }
    });
  }

  applyFilter(): void {
    const q = this.query.toLowerCase().trim();
    this.filteredLogistics = this.logistics.filter(item => (!this.reservedOnly || item.reserve) && item.description.toLowerCase().includes(q)).sort((a, b) => this.sortOrder === 'cost' ? (b.prixUnit * b.quantite - a.prixUnit * a.quantite) : a.description.localeCompare(b.description));
  }

  toggleFilter(): void {
    this.reservedOnly = !this.reservedOnly;
    this.applyFilter();
  }

  openAddForm(): void {
    this.form = this.emptyForm();
    this.editing = false;
    this.showForm = true;
    this.message = '';
    this.error = '';
  }

  openEditForm(item: LogisticsModel): void {
    this.form = { ...item };
    this.editing = true;
    this.showForm = true;
    this.message = '';
    this.error = '';
  }

  closeForm(): void {
    this.showForm = false;
    this.form = this.emptyForm();
  }

  save(): void {
    if (this.saving) return;
    if (!this.form.description.trim() || this.form.quantite <= 0 || !Number.isInteger(this.form.quantite) || this.form.prixUnit < 0 || !Number.isFinite(this.form.prixUnit) || !Number.isFinite(this.form.quantite) || Math.abs(this.form.prixUnit * 100 - Math.round(this.form.prixUnit * 100)) > 0.0001) {
      this.error = 'Enter a description, a positive integer quantity and a nonnegative price with at most two decimals.';
      return;
    }

    this.saving = true; this.error = '';
    const request = this.editing
      ? this.service.update(this.form)
      : this.service.add(this.form);

    request.pipe(finalize(() => this.changeDetector.markForCheck())).subscribe({
      next: () => {
        this.saving = false;
        this.message = this.editing
          ? 'Resource updated successfully.'
          : 'Resource created successfully.';
        this.closeForm();
        this.loadLogistics();
      },
      error: (err) => {
        this.saving = false; this.error = apiErrorMessage(err, 'Resource could not be saved.');
        console.error(err);
      }
    });
  }

  async deleteItem(id?: number): Promise<void> {
    if (id === undefined) return;

    if (!await this.confirmation.confirm('Archive this resource? Its reservation will be cleared. Historical associations are retained.', 'Archive resource')) return;

    this.service.delete(id).pipe(finalize(() => this.changeDetector.markForCheck())).subscribe({
      next: () => {
        this.message = 'Resource archived. Reservation cleared; historical associations are retained.';
        this.loadLogistics();
      },
      error: (err) => {
        this.error = apiErrorMessage(err, 'Resource could not be archived.');
        console.error(err);
      }
    });
  }

  calculateCost(id?: number): void {
    if (id === undefined) return;

    this.selectedId = id;
    this.totalCost = null;

    this.service.getTotalCost(id).pipe(finalize(() => this.changeDetector.markForCheck())).subscribe({
      next: (cost) => {
        this.totalCost = cost;
      },
      error: (err) => {
        this.error = apiErrorMessage(err, 'Resource cost is unavailable.');
        console.error(err);
      }
    });
  }

  get totalItems(): number {
    return this.logistics.length;
  }

  get reservedItems(): number {
    return this.logistics.filter(item => item.reserve).length;
  }

  get totalQuantity(): number {
    return this.logistics.reduce((sum, item) => sum + item.quantite, 0);
  }

  get estimatedTotal(): number {
    return this.logistics.reduce(
      (sum, item) => sum + item.prixUnit * item.quantite,
      0
    );
  }
}


