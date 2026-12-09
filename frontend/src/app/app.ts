import { ChangeDetectionStrategy, Component, inject } from '@angular/core';
import { GatewayAuthService } from './core/gateway-auth.service';
import { GatewayLoginComponent } from './core/gateway-login.component';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';

@Component({
  selector: 'app-root',
  imports: [GatewayLoginComponent, RouterOutlet, RouterLink, RouterLinkActive],
  templateUrl: './app.html',
  styleUrl: './app.scss',
  changeDetection: ChangeDetectionStrategy.OnPush
})
export class AppComponent { readonly auth = inject(GatewayAuthService); }
