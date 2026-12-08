package tn.fst.statistics.integration;
import java.util.function.Supplier;
import org.springframework.stereotype.Component;
import io.github.resilience4j.retry.*;
import io.github.resilience4j.ratelimiter.*;
import io.github.resilience4j.circuitbreaker.*;
@Component
public class DependencyCalls {
 private io.micrometer.core.instrument.MeterRegistry meters;
 @org.springframework.beans.factory.annotation.Autowired void metrics(io.micrometer.core.instrument.MeterRegistry meters){this.meters=meters;}
 private final RetryRegistry retry;private final RateLimiterRegistry limit;private final CircuitBreakerRegistry breaker;
 public DependencyCalls(RetryRegistry retry,RateLimiterRegistry limit,CircuitBreakerRegistry breaker){this.retry=retry;this.limit=limit;this.breaker=breaker;}
 public <T>T get(String name,Supplier<T> action){return RateLimiter.decorateSupplier(limit.rateLimiter(name),CircuitBreaker.decorateSupplier(breaker.circuitBreaker(name),Retry.decorateSupplier(retry.retry(name),()->{if(meters!=null)meters.counter("resilience.physical.attempts","name",name).increment();return action.get();}))).get();}
}
