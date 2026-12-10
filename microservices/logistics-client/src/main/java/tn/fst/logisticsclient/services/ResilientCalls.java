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
    public record Attempt(long sequence,long startedAtEpochMs){}
    private final java.util.concurrent.ConcurrentLinkedDeque<Attempt> timeline=new java.util.concurrent.ConcurrentLinkedDeque<>();
    private boolean captureTimeline;
    @org.springframework.beans.factory.annotation.Autowired void demoTimeline(org.springframework.core.env.Environment environment){captureTimeline=environment.acceptsProfiles(org.springframework.core.env.Profiles.of("demo"));}
    public ResilientCalls(RetryRegistry retries, RateLimiterRegistry limiters, CircuitBreakerRegistry breakers) {
        retry = retries.retry("logisticsService");
        limiter = limiters.rateLimiter("logisticsService");
        breaker = breakers.circuitBreaker("logisticsService");
        breaker.getEventPublisher().onStateTransition(event -> transitions.add(event.getStateTransition().name()));
    }
    public <T> T execute(Supplier<T> action) {
        // One permit per incoming logical call; one breaker sample after all retry attempts.
        Supplier<T> counted = () -> { long sequence=attempts.incrementAndGet(); if(captureTimeline){timeline.addLast(new Attempt(sequence,System.currentTimeMillis()));while(timeline.size()>128)timeline.pollFirst();} if(meters!=null)meters.counter("resilience.physical.attempts", "name", "logisticsService").increment(); return action.get(); };
        return RateLimiter.decorateSupplier(limiter,
                CircuitBreaker.decorateSupplier(breaker, Retry.decorateSupplier(retry, counted))).get();
    }
    public java.util.List<String> transitions() { return java.util.List.copyOf(transitions); }
    public long attempts() { return attempts.get(); }
    public java.util.List<Attempt> timeline(){return java.util.List.copyOf(timeline);}
    public CircuitBreaker breaker() { return breaker; }
}
