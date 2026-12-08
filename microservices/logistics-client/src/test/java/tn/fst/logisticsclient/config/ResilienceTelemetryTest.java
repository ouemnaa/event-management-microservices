package tn.fst.logisticsclient.config;

import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import io.github.resilience4j.ratelimiter.RequestNotPermitted;
import tn.fst.logisticsclient.services.ResilientCalls;
import static org.assertj.core.api.Assertions.*;

class ResilienceTelemetryTest {
 @Test void logicalPermissionsAreNotMultipliedByPhysicalRetries()throws Exception{
  var config=new ResilienceConfiguration();var p=new ResilienceProperties(3,Duration.ZERO,1,Duration.ofHours(1),Duration.ZERO,10,5,50,Duration.ofSeconds(10),3);
  var retries=config.retryRegistry(p);var limits=config.rateLimiterRegistry(p);var breakers=config.circuitBreakerRegistry(p);var meters=new SimpleMeterRegistry();
  config.resilienceMetrics(meters,retries,limits,breakers).run();
  var calls=new ResilientCalls(retries,limits,breakers);var n=new AtomicInteger();
  // Runtime service field injection meters physical attempts; the existing attempt counter is independently checked here.
  assertThat(calls.execute(()->{if(n.incrementAndGet()<3)throw new feign.RetryableException(503,"retry",feign.Request.HttpMethod.GET,(Long)null,feign.Request.create(feign.Request.HttpMethod.GET,"http://test",java.util.Map.of(),new byte[0],java.nio.charset.StandardCharsets.UTF_8,null));return "ok";})).isEqualTo("ok");
  assertThat(calls.attempts()).isEqualTo(3);
  assertThatThrownBy(()->calls.execute(()->"blocked")).isInstanceOf(RequestNotPermitted.class);
  assertThat(meters.get("resilience.logical.permits").tag("result","granted").counter().count()).isEqualTo(1);
  assertThat(meters.get("resilience.logical.permits").tag("result","rejected").counter().count()).isEqualTo(1);
  assertThat(calls.attempts()).isEqualTo(3);
 }
 @Test void existingAndDynamicallyCreatedBreakersPublishTransitionCounters()throws Exception{
  var config=new ResilienceConfiguration();var p=new ResilienceProperties(3,Duration.ZERO,5,Duration.ofSeconds(1),Duration.ZERO,10,5,50,Duration.ofSeconds(10),3);
  var retry=config.retryRegistry(p);var limit=config.rateLimiterRegistry(p);var breakers=config.circuitBreakerRegistry(p);var existing=breakers.circuitBreaker("existing");var meters=new SimpleMeterRegistry();
  config.resilienceMetrics(meters,retry,limit,breakers).run();existing.transitionToOpenState();var dynamic=breakers.circuitBreaker("dynamic");dynamic.transitionToOpenState();dynamic.transitionToHalfOpenState();
  assertThat(meters.get("resilience.circuit.transitions").tags("name","existing","transition","CLOSED_TO_OPEN").counter().count()).isEqualTo(1);
  assertThat(meters.get("resilience.circuit.transitions").tags("name","dynamic","transition","OPEN_TO_HALF_OPEN").counter().count()).isEqualTo(1);
 }
}
