package tn.fst.gateway;
import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.net.http.*;
import org.junit.jupiter.api.*;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(properties={"spring.config.name=isolated-test", "spring.config.import=", "spring.cloud.config.enabled=false", "eureka.client.enabled=false",
 "spring.cloud.gateway.server.webflux.routes[0].id=logistics",
 "spring.cloud.gateway.server.webflux.routes[0].uri=lb://logistics-service",
 "spring.cloud.gateway.server.webflux.routes[0].predicates[0]=Path=/logistics/**",
 "spring.cloud.gateway.server.webflux.routes[1].id=missing",
 "spring.cloud.gateway.server.webflux.routes[1].uri=lb://absent-service",
 "spring.cloud.gateway.server.webflux.routes[1].predicates[0]=Path=/missing/**"},
 webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class GatewayRoutingTest {
 static HttpServer downstream;
 static {
  try {
   downstream=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
   downstream.createContext("/logistics/7",exchange -> {
    byte[] body="{\"idLog\":7}".getBytes();
    exchange.getResponseHeaders().add("Content-Type","application/json");
    exchange.sendResponseHeaders(200,body.length); exchange.getResponseBody().write(body); exchange.close();
   }); downstream.start();
  } catch(Exception e) {throw new ExceptionInInitializerError(e);}
 }
 @DynamicPropertySource static void discovery(DynamicPropertyRegistry r) {
  r.add("spring.cloud.discovery.client.simple.instances.logistics-service[0].uri", () -> "http://127.0.0.1:"+downstream.getAddress().getPort());
 }
 @LocalServerPort int port;
 @AfterAll static void stop() {downstream.stop(0);}
 @Test void routesThroughDiscoveryAndPreservesPath() throws Exception {
  var response=HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/logistics/7")).build(),HttpResponse.BodyHandlers.ofString());
  assertThat(response.statusCode()).isEqualTo(200); assertThat(response.body()).contains("7");
 }
 @Test void unavailableServiceReturnsStructured503() throws Exception {
  var response=HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/missing/1")).build(),HttpResponse.BodyHandlers.ofString());
  assertThat(response.statusCode()).isEqualTo(503); assertThat(response.body()).contains("GATEWAY_UNAVAILABLE");
 }
}
