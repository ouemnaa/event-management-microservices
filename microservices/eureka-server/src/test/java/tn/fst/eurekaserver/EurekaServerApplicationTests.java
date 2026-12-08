package tn.fst.eurekaserver;
import java.net.URI;
import java.net.http.*;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import static org.assertj.core.api.Assertions.assertThat;
@SpringBootTest(webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class EurekaServerApplicationTests {
 @LocalServerPort int port;
 @Test void dashboardAndRegistryAvailableWithoutSelfRegistration() throws Exception {
  var http=HttpClient.newHttpClient();
  assertThat(http.send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/")).build(),HttpResponse.BodyHandlers.ofString()).statusCode()).isEqualTo(200);
  var r=http.send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/eureka/apps")).header("Accept","application/json").build(),HttpResponse.BodyHandlers.ofString());
  assertThat(r.statusCode()).isEqualTo(200);assertThat(r.body()).doesNotContain("EUREKA-SERVER");
 }
}
