package tn.fst.gateway;

import java.nio.charset.StandardCharsets;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.*;
import org.springframework.http.*;
import org.springframework.security.config.annotation.web.reactive.EnableWebFluxSecurity;
import org.springframework.security.config.web.server.ServerHttpSecurity;
import org.springframework.security.core.userdetails.*;
import org.springframework.security.crypto.factory.PasswordEncoderFactories;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.server.SecurityWebFilterChain;
import org.springframework.security.web.server.context.NoOpServerSecurityContextRepository;
import org.springframework.security.web.server.csrf.CookieServerCsrfTokenRepository;
import org.springframework.security.web.server.savedrequest.NoOpServerRequestCache;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.Mono;

@Configuration @EnableWebFluxSecurity
public class GatewaySecurity {
 @Bean PasswordEncoder passwordEncoder(){return PasswordEncoderFactories.createDelegatingPasswordEncoder();}
 @Bean ReactiveUserDetailsService operators(@Value("${gateway.auth.username:${GATEWAY_USERNAME:}}") String username,
   @Value("${gateway.auth.password-hash:${GATEWAY_PASSWORD_HASH:}}") String hash){
  if(username.isBlank()||username.contains(":")||!hash.startsWith("{pbkdf2@SpringSecurity_v5_8}"))throw new IllegalStateException("Configure GATEWAY_USERNAME and an encoded GATEWAY_PASSWORD_HASH; no default credentials are permitted");
  return new MapReactiveUserDetailsService(User.withUsername(username).password(hash).roles("OPERATOR").build());
 }
 static Mono<Void> error(ServerWebExchange exchange,HttpStatus status,String message){
  exchange.getResponse().setStatusCode(status);exchange.getResponse().getHeaders().setContentType(MediaType.APPLICATION_JSON);
  exchange.getResponse().getHeaders().setCacheControl("no-store");
  if(status==HttpStatus.UNAUTHORIZED&&(exchange.getRequest().getPath().value().startsWith("/swagger-ui/")||exchange.getRequest().getPath().value().startsWith("/openapi/")||exchange.getRequest().getPath().value().startsWith("/v3/api-docs/")))exchange.getResponse().getHeaders().set(HttpHeaders.WWW_AUTHENTICATE,"Basic realm=\"Eventra documentation\"");
  return exchange.getResponse().writeWith(Mono.just(exchange.getResponse().bufferFactory().wrap(("{\"status\":"+status.value()+",\"message\":\""+message+"\"}").getBytes(StandardCharsets.UTF_8))));
 }
 @Bean SecurityWebFilterChain security(ServerHttpSecurity http){
  var csrf=new CookieServerCsrfTokenRepository();csrf.setCookiePath("/");
  return http.securityContextRepository(NoOpServerSecurityContextRepository.getInstance())
   .requestCache(cache->cache.requestCache(NoOpServerRequestCache.getInstance()))
   .authorizeExchange(routes->routes.pathMatchers(HttpMethod.GET,"/actuator/health","/actuator/health/**","/actuator/prometheus").permitAll().anyExchange().hasRole("OPERATOR"))
   .httpBasic(basic->basic.authenticationEntryPoint((exchange,error)->error(exchange,HttpStatus.UNAUTHORIZED,"Authentication required or credentials invalid")))
   .exceptionHandling(errors->errors.authenticationEntryPoint((exchange,error)->error(exchange,HttpStatus.UNAUTHORIZED,"Authentication required or credentials invalid"))
    .accessDeniedHandler((exchange,error)->error(exchange,HttpStatus.FORBIDDEN,"Access denied; check permissions and the CSRF token for writes")))
   .csrf(config->config.csrfTokenRepository(csrf))
   .formLogin(ServerHttpSecurity.FormLoginSpec::disable).logout(ServerHttpSecurity.LogoutSpec::disable).build();
 }
}
