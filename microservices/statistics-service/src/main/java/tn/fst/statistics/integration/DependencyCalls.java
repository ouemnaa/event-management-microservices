package tn.fst.statistics.integration;
import java.util.function.Supplier;
import org.springframework.stereotype.Component;
import io.github.resilience4j.retry.*;
import io.github.resilience4j.ratelimiter.*;
import io.github.resilience4j.circuitbreaker.*;
@Component
public class DependencyCalls {
 private final RetryRegistry retry;private final RateLimiterRegistry limit;private final CircuitBreakerRegistry breaker;
 public DependencyCalls(RetryRegistry retry,RateLimiterRegistry limit,CircuitBreakerRegistry breaker){this.retry=retry;this.limit=limit;this.breaker=breaker;}
 public <T>T get(String name,Supplier<T> action){return RateLimiter.decorateSupplier(limit.rateLimiter(name),CircuitBreaker.decorateSupplier(breaker.circuitBreaker(name),Retry.decorateSupplier(retry.retry(name),action))).get();}
}
