package tn.fst.gateway;
import java.security.Principal;
import java.util.Map;
import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.security.web.server.csrf.CsrfToken;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.Mono;

@RestController
public class GatewaySessionController {
 /** Basic is checked per request; this endpoint issues a browser CSRF token, not an auth session. */
 @GetMapping("/auth/session") public Mono<ResponseEntity<Map<String,String>>> session(ServerWebExchange exchange,Principal principal){
  Mono<CsrfToken> token=exchange.getAttribute(CsrfToken.class.getName());
  if(token==null)return Mono.error(new org.springframework.web.server.ResponseStatusException(org.springframework.http.HttpStatus.SERVICE_UNAVAILABLE,"CSRF protection unavailable"));
  return token.map(value->ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(Map.of("username",principal.getName(),"csrfToken",value.getToken(),"csrfHeader",value.getHeaderName())));
 }
}
