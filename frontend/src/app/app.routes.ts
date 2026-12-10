import { EventEditorComponent } from './features/event-editor.component';
import { AppComponent as ManagementComponent } from './features/management/app.component';
import { Logistics } from './pages/logistics/logistics';
import { Routes } from '@angular/router';
import { DashboardComponent } from './features/dashboard.component';
import { EventDetailComponent } from './features/event-detail.component';
import { EventsListComponent } from './features/events-list.component';

export const routes: Routes = [
  { path: 'architecture-lab', loadComponent: () => import('./features/architecture-lab.component').then(m => m.ArchitectureLabComponent), title: 'Architecture Lab | Eventra' },
  { path: 'management', component: ManagementComponent, title: 'Participants and resources' },
  { path: 'logistics', component: Logistics, title: 'Logistics' },
  { path: 'dashboard', component: DashboardComponent, title: 'Dashboard · Events' },
  { path: 'events', component: EventsListComponent, title: 'Events · Events' },
  { path: 'events/new', component: EventEditorComponent, title: 'Create event' },
  { path: 'events/:id/edit', component: EventEditorComponent, title: 'Edit event' },
  { path: 'events/:id', component: EventDetailComponent, title: 'Event details · Events' },
  { path: '', pathMatch: 'full', redirectTo: 'dashboard' },
  { path: '**', redirectTo: 'dashboard' }
];
