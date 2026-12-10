import { Component, inject } from '@angular/core';
import { ConfirmationService } from './confirmation.service';
import { DialogFocusDirective } from './dialog-focus.directive';
import { IconComponent } from './icon.component';

@Component({
selector: 'app-confirmation', standalone: true, imports: [IconComponent, DialogFocusDirective], template: `
@if(confirmation.request();as request){
 <div class="overlay" (click)="confirmation.answer(false)">
  <section class="dialog" appDialogFocus role="alertdialog" aria-modal="true" aria-labelledby="confirm-title" aria-describedby="confirm-message" (click)="$event.stopPropagation()" (keydown.escape)="confirmation.answer(false)">
   <div class="dialog-head"><h2 id="confirm-title">Confirm action</h2><app-icon name="alert" /></div>
   <p class="muted" id="confirm-message">{{request.message}}</p>
   <div class="form-actions"><button (click)="confirmation.answer(false)">Cancel</button><button class="primary" (click)="confirmation.answer(true)">{{request.action}}</button></div>
  </section>
 </div>
}`})
export class ConfirmationComponent { readonly confirmation = inject(ConfirmationService); }
