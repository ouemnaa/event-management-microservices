package tn.fst.logisticsclient.services;

import java.util.function.Supplier;
import java.util.concurrent.atomic.AtomicLong;
import io.github.resilience4j.retry.*;
import io.github.resilience4j.ratelimiter.*;
import io.github.resilience4j.circuitbreaker.*;
import org.springframework.stereotype.Component;

@Component
public class ResilientCalls {
    private final Retry retry;
    private final RateLimiter limiter;
    private final CircuitBreaker breaker;
    private final java.util.List<String> transitions = new java.util.concurrent.CopyOnWriteArrayList<>();
    private io.micrometer.core.instrument.MeterRegistry meters;
    @org.springframework.beans.factory.annotation.Autowired void metrics(io.micrometer.core.instrument.MeterRegistry meters){this.meters=meters;}
    private final AtomicLong attempts = new AtomicLong();
    public ResilientCalls(RetryRegistry retries, RateLimiterRegistry limiters, CircuitBreakerRegistry breakers) {
        retry = retries.retry("logisticsService");
        limiter = limiters.rateLimiter("logisticsService");
        breaker = breakers.circuitBreaker("logisticsService");
        breaker.getEventPublisher().onStateTransition(event -> transitions.add(event.getStateTransition().name()));
    }
    public <T> T execute(Supplier<T> action) {
        // One permit per incoming logical call; one breaker sample after all retry attempts.
        Supplier<T> counted = () -> { attempts.incrementAndGet(); if(meters!=null)meters.counter("resilience.physical.attempts", "name", "logisticsService").increment(); return action.get(); };
        return RateLimiter.decorateSupplier(limiter,
                CircuitBreaker.decorateSupplier(breaker, Retry.decorateSupplier(retry, counted))).get();
    }
    public java.util.List<String> transitions() { return java.util.List.copyOf(transitions); }
    public long attempts() { return attempts.get(); }
    public CircuitBreaker breaker() { return breaker; }
}
