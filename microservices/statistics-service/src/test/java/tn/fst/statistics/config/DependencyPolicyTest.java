package tn.fst.statistics.config;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.assertj.core.api.Assertions.*;
import tn.fst.statistics.integration.DependencyCalls;
class DependencyPolicyTest {
 @Test void retriesOnlyTransientFailuresAndIsolatesDependencyBreakers(){
  var config=new ResilienceConfiguration();var p=new ResilienceProperties(3,Duration.ofMillis(1),100,Duration.ofSeconds(1),Duration.ZERO,10,2,50,Duration.ofSeconds(10),1);
  var breakers=config.circuitBreakerRegistry(p);var calls=new DependencyCalls(config.retryRegistry(p),config.rateLimiterRegistry(p),breakers);
  var n=new AtomicInteger();
  var request=feign.Request.create(feign.Request.HttpMethod.GET,"http://test",java.util.Map.of(),new byte[0],java.nio.charset.StandardCharsets.UTF_8,null);
  var error=feign.FeignException.errorStatus("get",feign.Response.builder().request(request).status(503).reason("outage").headers(java.util.Map.of()).build());
  for(int i=0;i<2;i++)assertThatThrownBy(()->calls.get("events",()->{n.incrementAndGet();throw error;})).isInstanceOf(feign.FeignException.class);
  assertThat(n).hasValue(6);assertThat(breakers.circuitBreaker("events").getState()).isEqualTo(io.github.resilience4j.circuitbreaker.CircuitBreaker.State.OPEN);
  assertThat(calls.get("participants",()->"ok")).isEqualTo("ok");
 }
}
