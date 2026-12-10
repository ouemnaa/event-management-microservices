package tn.fst.logisticsclient;

import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.net.http.*;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import tn.fst.logisticsclient.services.ResilientCalls;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(properties={"spring.config.name=isolated-test", "spring.config.import=", "spring.cloud.config.enabled=false", "eureka.client.enabled=false",
 "spring.cloud.openfeign.client.config.default.read-timeout=1000", "logistics.resilience.permits=100",
 "logistics.resilience.retry-delay=1ms"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class FeignHttpTest {
 static HttpServer backend;
 static AtomicInteger attempts=new AtomicInteger();
 static volatile int status=200;
 static volatile long delay;
 static volatile String body="";
 static {
  try {
   backend=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
   backend.setExecutor(java.util.concurrent.Executors.newCachedThreadPool(r -> {var t=new Thread(r);t.setDaemon(true);return t;}));
   backend.createContext("/logistics/1", exchange -> {
    attempts.incrementAndGet(); int result=status; String payload=body; long sleep=delay;
    try {Thread.sleep(sleep);} catch(InterruptedException e){Thread.currentThread().interrupt();}
    try {
     byte[] bytes=payload.getBytes();exchange.getResponseHeaders().add("Content-Type","application/json");
     exchange.sendResponseHeaders(result,bytes.length);exchange.getResponseBody().write(bytes);
    } finally {exchange.close();}
   }); backend.start();
  }catch(Exception e){throw new ExceptionInInitializerError(e);}
 }
 @DynamicPropertySource static void properties(DynamicPropertyRegistry r){
  r.add("spring.cloud.openfeign.client.config.logistics-service.url", () -> "http://127.0.0.1:"+backend.getAddress().getPort());
 }
 @LocalServerPort int port;
 @Autowired ResilientCalls calls;
 @BeforeEach void reset(){attempts.set(0);status=200;delay=0;body="{\"idLog\":1,\"description\":\"chairs\",\"reserve\":true,\"prixUnit\":2,\"quantite\":4}";calls.breaker().reset();}
 @AfterAll static void stop(){backend.stop(0);}
 HttpResponse<String> get(String path) throws Exception {
  return HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+path)).build(),HttpResponse.BodyHandlers.ofString());
 }
 @Test void feignDecodesRealHttpResponse() throws Exception {
  var response=get("/client/logistics/1"); assertThat(response.statusCode()).isEqualTo(200);
  assertThat(response.body()).contains("chairs");assertThat(attempts).hasValue(1);
 }
 @Test void transientFailureRetriesAndReturnsExplicitFallback() throws Exception {
  status=503;body="{}";var response=get("/client/logistics/1");
  assertThat(response.statusCode()).isEqualTo(503);assertThat(response.body()).contains("DOWNSTREAM_UNAVAILABLE","degraded");
  assertThat(attempts).hasValue(3);
 }
 @Test void business404PassesThroughWithoutRetry() throws Exception {
  status=404;body="{}";assertThat(get("/client/logistics/1").statusCode()).isEqualTo(404);assertThat(attempts).hasValue(1);
 }
 @Test void incorrectResponseReturns502WithoutRetry() throws Exception {
  body="{\"idLog\":1,\"description\":\"bad\",\"reserve\":true,\"prixUnit\":-2,\"quantite\":1}";
  var response=get("/client/logistics/1");assertThat(response.statusCode()).isEqualTo(502);
  assertThat(response.body()).contains("INVALID_DOWNSTREAM_RESPONSE");assertThat(attempts).hasValue(1);
 }
 @Test void malformedJsonReturns502WithoutRetry() throws Exception {
  body="invalid-json";
  assertThat(get("/client/logistics/1").statusCode()).isEqualTo(502);assertThat(attempts).hasValue(1);
 }
 @Test void wrongEntityIdReturns502WithoutRetry() throws Exception {
  body=body.replace("\"idLog\":1", "\"idLog\":2");
  assertThat(get("/client/logistics/1").statusCode()).isEqualTo(502);assertThat(attempts).hasValue(1);
 }
 @Test void timeoutRetriesAndReturns504() throws Exception {
  delay=1500;assertThat(get("/client/logistics/1").statusCode()).isEqualTo(504);assertThat(attempts).hasValue(3);
 }
 @Test void openCircuitReturnsFallbackWithoutNetwork() throws Exception {
  calls.breaker().transitionToOpenState();var response=get("/client/logistics/1");
  assertThat(response.statusCode()).isEqualTo(503);assertThat(response.body()).contains("CIRCUIT_OPEN");assertThat(attempts).hasValue(0);
 }
 @Test void documentsConsumerFallbackAndRateLimits() throws Exception {
  var response=get("/v3/api-docs");assertThat(response.statusCode()).isEqualTo(200);
  var schema=new tools.jackson.databind.ObjectMapper().readTree(response.body());
  assertThat(schema.at("/paths/~1client~1instance/get/responses/429/description").asString()).contains("quota");
  assertThat(schema.at("/paths/~1client~1instance/get/responses/503/description").asString()).contains("unavailable");
 }
 @Test void faultControlsAreDisabledOutsideDemo() throws Exception {
  assertThat(get("/client/faults/slow").statusCode()).isEqualTo(404);
 }
}
