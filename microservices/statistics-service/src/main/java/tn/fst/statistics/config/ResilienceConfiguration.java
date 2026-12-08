package tn.fst.statistics.config;

import feign.FeignException;
import feign.RetryableException;
import feign.Retryer;
import io.github.resilience4j.retry.*;
import io.github.resilience4j.ratelimiter.*;
import io.github.resilience4j.circuitbreaker.*;
import io.github.resilience4j.micrometer.tagged.*;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.*;

@Configuration
@EnableConfigurationProperties(ResilienceProperties.class)
public class ResilienceConfiguration {
    public static boolean transientFailure(Throwable error) {
        // Feign can classify a 4xx with Retry-After as RetryableException.
        // Business rejections still must not consume three attempts.
        if (businessFailure(error)) return false;
        return error instanceof RetryableException || error instanceof FeignException f
                && (f.status() == 500 || f.status() == 502 || f.status() == 503 || f.status() == 504);
    }
    public static boolean businessFailure(Throwable error) {
        return error instanceof FeignException f && f.status() >= 400 && f.status() < 500;
    }
    @Bean Retryer feignRetryer() { return Retryer.NEVER_RETRY; }
    @Bean RetryRegistry retryRegistry(ResilienceProperties p) {
        return RetryRegistry.of(RetryConfig.custom().maxAttempts(p.maxAttempts())
                .waitDuration(p.retryDelay()).retryOnException(ResilienceConfiguration::transientFailure).build());
    }
    @Bean RateLimiterRegistry rateLimiterRegistry(ResilienceProperties p) {
        return RateLimiterRegistry.of(RateLimiterConfig.custom().limitForPeriod(p.permits())
                .limitRefreshPeriod(p.refreshPeriod()).timeoutDuration(p.permitTimeout()).build());
    }
    @Bean CircuitBreakerRegistry circuitBreakerRegistry(ResilienceProperties p) {
        return CircuitBreakerRegistry.of(CircuitBreakerConfig.custom().slidingWindowSize(p.windowSize())
                .minimumNumberOfCalls(p.minimumCalls()).failureRateThreshold(p.failureThreshold())
                .waitDurationInOpenState(p.openDuration()).permittedNumberOfCallsInHalfOpenState(p.halfOpenCalls())
                .ignoreException(ResilienceConfiguration::businessFailure).build());
    }
    @Bean org.springframework.boot.CommandLineRunner resilienceMetrics(MeterRegistry meters,
            RetryRegistry retry, RateLimiterRegistry limiter, CircuitBreakerRegistry breaker) {
        return args -> {
            TaggedRetryMetrics.ofRetryRegistry(retry).bindTo(meters);
            TaggedRateLimiterMetrics.ofRateLimiterRegistry(limiter).bindTo(meters);
            TaggedCircuitBreakerMetrics.ofCircuitBreakerRegistry(breaker).bindTo(meters);
            java.util.function.Consumer<io.github.resilience4j.ratelimiter.RateLimiter> bindLimiter = entry -> {
                entry.getEventPublisher().onSuccess(e -> meters.counter("resilience.logical.permits", "name", entry.getName(), "result", "granted").increment());
                entry.getEventPublisher().onFailure(e -> meters.counter("resilience.logical.permits", "name", entry.getName(), "result", "rejected").increment());
            };
            limiter.getAllRateLimiters().forEach(bindLimiter);
            limiter.getEventPublisher().onEntryAdded(e -> bindLimiter.accept(e.getAddedEntry()));
            java.util.function.Consumer<io.github.resilience4j.circuitbreaker.CircuitBreaker> bindBreaker = entry ->
                entry.getEventPublisher().onStateTransition(e -> meters.counter("resilience.circuit.transitions", "name", entry.getName(), "transition", e.getStateTransition().name()).increment());
            breaker.getAllCircuitBreakers().forEach(bindBreaker);
            breaker.getEventPublisher().onEntryAdded(e -> bindBreaker.accept(e.getAddedEntry()));
        };
    }
}
