package tn.fst.logisticsclient.services;

import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.springframework.core.env.StandardEnvironment;
import io.github.resilience4j.retry.*;
import io.github.resilience4j.ratelimiter.*;
import io.github.resilience4j.circuitbreaker.*;
import static org.assertj.core.api.Assertions.*;

class DemoAttemptTelemetryTest {
 private ResilientCalls calls(boolean demo){
  var retries=RetryRegistry.of(RetryConfig.custom().maxAttempts(3).waitDuration(Duration.ofMillis(500)).build());
  var limits=RateLimiterRegistry.of(RateLimiterConfig.custom().limitForPeriod(1000).limitRefreshPeriod(Duration.ofSeconds(1)).timeoutDuration(Duration.ZERO).build());
  var calls=new ResilientCalls(retries,limits,CircuitBreakerRegistry.ofDefaults());
  var environment=new StandardEnvironment();if(demo)environment.setActiveProfiles("demo");calls.demoTimeline(environment);return calls;
 }
 @Test void demoReportsActualAttemptSpacingAndPhysicalCount(){
  var calls=calls(true);var actions=new AtomicInteger();
  String value=calls.execute(()->{if(actions.incrementAndGet()<3)throw new IllegalStateException("temporary test failure");return "recovered";});
  assertThat(value).isEqualTo("recovered");assertThat(calls.attempts()).isEqualTo(3);assertThat(calls.timeline()).hasSize(3);
  assertThat(calls.timeline().get(1).startedAtEpochMs()-calls.timeline().get(0).startedAtEpochMs()).isGreaterThanOrEqualTo(450);
  assertThat(calls.timeline().get(2).startedAtEpochMs()-calls.timeline().get(1).startedAtEpochMs()).isGreaterThanOrEqualTo(450);
 }
 @Test void timelineIsBoundedAndContainsNoBusinessPayload(){var calls=calls(true);for(int i=0;i<140;i++)calls.execute(()->"private payload not recorded");assertThat(calls.timeline()).hasSize(128);assertThat(calls.timeline().get(0).sequence()).isEqualTo(13);assertThat(calls.timeline().get(127).sequence()).isEqualTo(140);}
 @Test void productionDoesNotCaptureDemoTimeline(){var calls=calls(false);calls.execute(()->"ok");assertThat(calls.attempts()).isEqualTo(1);assertThat(calls.timeline()).isEmpty();}
}
