import { GatewayLoginComponent } from './core/gateway-login.component';
import { GatewayAuthService } from './core/gateway-auth.service';
import { ConfirmationComponent } from './core/confirmation.component';
import { ChangeDetectionStrategy, Component, inject } from '@angular/core';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { IconComponent } from './core/icon.component';

@Component({
  selector: 'app-root',
  imports: [GatewayLoginComponent, RouterOutlet, RouterLink, RouterLinkActive, IconComponent, ConfirmationComponent],
  templateUrl: './app.html',
  styleUrl: './app.scss',
  styles: ['.gateway-account{display:flex;align-items:center;gap:14px}.gateway-account button{font-size:11px}'],
  changeDetection: ChangeDetectionStrategy.OnPush
})
export class AppComponent { readonly auth=inject(GatewayAuthService); }
