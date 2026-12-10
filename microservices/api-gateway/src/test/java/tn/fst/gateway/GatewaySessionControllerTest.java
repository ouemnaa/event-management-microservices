package tn.fst.gateway;

import org.junit.jupiter.api.Test;
import org.springframework.mock.http.server.reactive.MockServerHttpRequest;
import org.springframework.mock.web.server.MockServerWebExchange;
import org.springframework.security.web.server.csrf.CsrfToken;
import org.springframework.security.web.server.csrf.DefaultCsrfToken;
import org.springframework.web.server.ResponseStatusException;
import reactor.core.publisher.Mono;
import reactor.test.StepVerifier;
import static org.assertj.core.api.Assertions.assertThat;

class GatewaySessionControllerTest {
 @Test void missingCsrfInfrastructureFailsClosedWith503(){
  var exchange=MockServerWebExchange.from(MockServerHttpRequest.get("/auth/session"));
  StepVerifier.create(new GatewaySessionController().session(exchange,()->"operator"))
   .expectErrorSatisfies(error->{assertThat(error).isInstanceOf(ResponseStatusException.class);assertThat(((ResponseStatusException)error).getStatusCode().value()).isEqualTo(503);}).verify();
 }
 @Test void sessionReturnsMaskedTokenAndNeverCachesCredentials(){
  var exchange=MockServerWebExchange.from(MockServerHttpRequest.get("/auth/session"));
  exchange.getAttributes().put(CsrfToken.class.getName(),Mono.just(new DefaultCsrfToken("X-XSRF-TOKEN","_csrf","masked-token")));
  StepVerifier.create(new GatewaySessionController().session(exchange,()->"operator"))
   .assertNext(response->{assertThat(response.getBody()).containsEntry("username","operator").containsEntry("csrfToken","masked-token");assertThat(response.getHeaders().getCacheControl()).isEqualTo("no-store");}).verifyComplete();
 }
}
