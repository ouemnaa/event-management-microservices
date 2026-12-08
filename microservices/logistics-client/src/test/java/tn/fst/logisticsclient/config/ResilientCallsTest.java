package tn.fst.logisticsclient.config;

import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import feign.*;
import io.github.resilience4j.retry.*;
import io.github.resilience4j.ratelimiter.*;
import io.github.resilience4j.circuitbreaker.*;
import org.junit.jupiter.api.Test;
import tn.fst.logisticsclient.config.*;
import tn.fst.logisticsclient.services.*;
import static org.assertj.core.api.Assertions.*;

class ResilientCallsTest {
    ResilientCalls calls(Duration delay, int permits, Duration period, int min, Duration open) {
        var p = new ResilienceProperties(3,delay,permits,period,Duration.ZERO,10,min,50,open,1);
        var config=new ResilienceConfiguration();
        return new ResilientCalls(config.retryRegistry(p),config.rateLimiterRegistry(p),config.circuitBreakerRegistry(p));
    }
    FeignException http(int status) {
        var request=Request.create(Request.HttpMethod.GET,"http://test/logistics/1",java.util.Map.of(),new byte[0],java.nio.charset.StandardCharsets.UTF_8,null);
        return FeignException.errorStatus("test", Response.builder().request(request).status(status).reason("test").headers(java.util.Map.of()).body("failure",java.nio.charset.StandardCharsets.UTF_8).build());
    }
    @Test void retriesExactlyThreeTimesWith500msDelay() {
        var calls=calls(Duration.ofMillis(500),5,Duration.ofSeconds(1),5,Duration.ofSeconds(10));
        var count=new AtomicInteger(); long start=System.nanoTime();
        assertThatThrownBy(() -> calls.execute(() -> {count.incrementAndGet(); throw http(503);})).isInstanceOf(FeignException.class);
        assertThat(count).hasValue(3);
        assertThat(Duration.ofNanos(System.nanoTime()-start)).isGreaterThanOrEqualTo(Duration.ofMillis(1000));
    }
    @Test void retryCanRecover() {
        var calls=calls(Duration.ofMillis(1),5,Duration.ofSeconds(1),5,Duration.ofSeconds(10));
        var n=new AtomicInteger();
        assertThat(calls.execute(() -> {if(n.incrementAndGet()<3) throw http(503); return "ok";})).isEqualTo("ok");
        assertThat(n).hasValue(3);
    }
    @Test void businessErrorsAreNotRetriedOrCountedAsFailures() {
        var calls=calls(Duration.ZERO,5,Duration.ofSeconds(1),5,Duration.ofSeconds(10));
        assertThatThrownBy(() -> calls.execute(() -> {throw http(404);})).isInstanceOf(FeignException.class);
        assertThat(calls.attempts()).isEqualTo(1);
        assertThat(calls.breaker().getMetrics().getNumberOfFailedCalls()).isZero();
    }
    @Test void fivePermitsThenRejectWithoutDownstreamCallAndRefresh() throws Exception {
        var calls=calls(Duration.ZERO,5,Duration.ofSeconds(1),5,Duration.ofSeconds(10));
        for(int i=0;i<5;i++) calls.execute(() -> "ok");
        assertThatThrownBy(() -> calls.execute(() -> "extra")).isInstanceOf(RequestNotPermitted.class);
        assertThat(calls.attempts()).isEqualTo(5);
        Thread.sleep(1050);
        assertThat(calls.execute(() -> "refreshed")).isEqualTo("refreshed");
    }
    @Test void breakerOpensShortCircuitsAndRecoversThroughHalfOpen() throws Exception {
        var calls=calls(Duration.ZERO,100,Duration.ofSeconds(1),2,Duration.ofMillis(30));
        for(int i=0;i<2;i++) assertThatThrownBy(() -> calls.execute(() -> {throw http(503);})).isInstanceOf(FeignException.class);
        assertThat(calls.breaker().getState()).isEqualTo(CircuitBreaker.State.OPEN);
        assertThatThrownBy(() -> calls.execute(() -> "blocked")).isInstanceOf(CallNotPermittedException.class);
        assertThat(calls.attempts()).isEqualTo(6);
        Thread.sleep(50);
        var observed=new java.util.ArrayList<String>();
        calls.execute(() -> {observed.add(calls.breaker().getState().name()); return "ok";});
        assertThat(observed).containsExactly("HALF_OPEN");
        assertThat(calls.breaker().getState()).isEqualTo(CircuitBreaker.State.CLOSED);
    }
    @Test void incorrectResponseIsRecordedButNotRetried() {
        var calls=calls(Duration.ZERO,5,Duration.ofSeconds(1),5,Duration.ofSeconds(10));
        assertThatThrownBy(() -> calls.execute(() -> LogisticsResilientService.validate(null)))
            .isInstanceOf(LogisticsResilientService.InvalidDownstreamResponse.class);
        assertThat(calls.attempts()).isEqualTo(1);
        assertThat(calls.breaker().getMetrics().getNumberOfFailedCalls()).isEqualTo(1);
    }
}
