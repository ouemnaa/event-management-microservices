package tn.fst.gateway;

import java.net.*;
import java.net.http.*;
import java.nio.file.*;
import java.util.UUID;
import org.junit.jupiter.api.*;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import static org.assertj.core.api.Assertions.*;

@SpringBootTest(properties={"spring.config.name=isolated-test","spring.config.import=","spring.cloud.config.enabled=false","eureka.client.enabled=false","spring.profiles.active=architecture-lab","architecture-lab.enabled=true"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class ArchitectureLabHttpTest extends GatewaySecurityFixture {
 static final Path root=Path.of("target/lab-http-test-"+UUID.randomUUID()).toAbsolutePath();
 static{try{Files.createDirectories(root);Files.writeString(root.resolve("state.json"),"{\"status\":\"running\",\"settings\":{\"ArchitectureLab\":false}}");}catch(Exception e){throw new ExceptionInInitializerError(e);}}
 @DynamicPropertySource static void paths(DynamicPropertyRegistry registry){registry.add("architecture-lab.repository",()->root.toString());registry.add("architecture-lab.state-file",()->"state.json");}
 @LocalServerPort int port;
 final HttpClient client=HttpClient.newBuilder().cookieHandler(new CookieManager(null,CookiePolicy.ACCEPT_ALL)).build();
 HttpResponse<String> get(String path,String authorization)throws Exception {var builder=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+path));if(authorization!=null)builder.header("Authorization",authorization);return client.send(builder.GET().build(),HttpResponse.BodyHandlers.ofString());}
 HttpResponse<String> post(String body,boolean csrf)throws Exception {
  var builder=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/lab/runs")).header("Authorization",basic()).header("Content-Type","application/json");
  if(csrf){var session=get("/auth/session",basic());var token=new tools.jackson.databind.json.JsonMapper().readTree(session.body()).get("csrfToken").asString();builder.header("X-XSRF-TOKEN",token);}
  return client.send(builder.POST(HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());
 }
 @Test void labRequiresAuthenticationEvenWhenProfileEnabled()throws Exception{assertThat(get("/lab/runs",null).statusCode()).isEqualTo(401);}
 @Test void unsafeLabCallsRequireCsrfEvenWithOperatorAuthentication()throws Exception{assertThat(post("{\"scenario\":\"recovery\",\"confirmed\":true}",false).statusCode()).isEqualTo(403);}
 @Test void shellLikeOperationIsRejectedBeforeLaunch()throws Exception{assertThat(post("{\"scenario\":\"powershell.exe -Command whoami\",\"confirmed\":true}",true).statusCode()).isEqualTo(400);}
 @Test void disruptionConfirmationCannotBeOmitted()throws Exception{assertThat(post("{\"scenario\":\"recovery\",\"confirmed\":false}",true).statusCode()).isEqualTo(409);}
 @Test void explicitLauncherModeIsRequiredInAdditionToProfile()throws Exception{assertThat(post("{\"scenario\":\"recovery\",\"confirmed\":true}",true).statusCode()).isEqualTo(403);assertThat(get("/lab/status",basic()).statusCode()).isEqualTo(403);}
 @Test void protectedHistoryNeverExposesOperatorLogs()throws Exception{assertThat(get("/lab/runs",basic()).body()).isEqualTo("[]");assertThat(get("/lab/runs/credentials.clixml",basic()).statusCode()).isEqualTo(400);}
}
