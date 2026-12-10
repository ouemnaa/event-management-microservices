package tn.fst.gateway;
import java.net.*;
import java.net.http.*;
import org.junit.jupiter.api.*;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(properties={"spring.config.name=isolated-test","spring.config.import=","spring.cloud.config.enabled=false","eureka.client.enabled=false","management.endpoints.web.exposure.include=health,prometheus","management.prometheus.metrics.export.enabled=true"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class GatewaySecurityTest extends GatewaySecurityFixture {
 @LocalServerPort int port;
 HttpClient client=HttpClient.newBuilder().cookieHandler(new CookieManager(null,CookiePolicy.ACCEPT_ALL)).build();
 HttpResponse<String> request(String path,String auth,String method,String csrf)throws Exception{
  var request=HttpRequest.newBuilder(URI.create("http://localhost:"+port+path)).method(method,HttpRequest.BodyPublishers.noBody());
  if(auth!=null)request.header("Authorization",auth);if(csrf!=null)request.header("X-XSRF-TOKEN",csrf);
  return client.send(request.build(),HttpResponse.BodyHandlers.ofString());
 }
 @Test void businessReadRequiresAuthentication()throws Exception{assertThat(request("/api/v1/events",null,"GET",null).statusCode()).isEqualTo(401);}
 @Test void labRemainsProtectedAndDisabledOutsideExplicitProfile()throws Exception{
  assertThat(request("/lab/status",null,"GET",null).statusCode()).isEqualTo(401);
  assertThat(request("/lab/status",basic(),"GET",null).statusCode()).isEqualTo(404);
  assertThat(request("/lab/runs",basic(),"POST",null).statusCode()).isEqualTo(403);
 }
 @Test void invalidCredentialsAreRejected()throws Exception{assertThat(request("/auth/session","Basic aW52YWxpZDppbnZhbGlk","GET",null).statusCode()).isEqualTo(401);}
 @Test void authenticatedIdentityAndMaskedCsrfAvailable()throws Exception{var r=request("/auth/session",basic(),"GET",null);assertThat(r.statusCode()).isEqualTo(200);assertThat(r.body()).contains(USER,"csrfToken");assertThat(r.headers().firstValue("Cache-Control").orElse("")).contains("no-store");}
 @Test void csrfRequiredEvenWithValidBasic()throws Exception{assertThat(request("/api/v1/events",basic(),"POST",null).statusCode()).isEqualTo(403);}
 @Test void validCsrfReachesApplicationHandler()throws Exception{var session=request("/auth/session",basic(),"GET",null);var json=new tools.jackson.databind.json.JsonMapper().readTree(session.body());assertThat(request("/auth/session",basic(),"POST",json.get("csrfToken").asString()).statusCode()).isEqualTo(405);}
 @Test void healthAndMetricsRemainPublic()throws Exception{assertThat(request("/actuator/health",null,"GET",null).statusCode()).isEqualTo(200);assertThat(request("/actuator/prometheus",null,"GET",null).statusCode()).isEqualTo(200);}
 @Test void diagnosticsAreProtected()throws Exception{assertThat(request("/instance",null,"GET",null).statusCode()).isEqualTo(401);assertThat(request("/client/instance",null,"GET",null).statusCode()).isEqualTo(401);}
 @Test void documentationIsProtected()throws Exception{assertThat(request("/v3/api-docs/swagger-config",null,"GET",null).statusCode()).isEqualTo(401);assertThat(request("/v3/api-docs/swagger-config",basic(),"GET",null).body()).contains("openapi/events","openapi/participants","supportedSubmitMethods");}
 @Test void crossOriginWriteWithoutTokenDenied()throws Exception{var r=client.send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/api/v1/events")).header("Authorization",basic()).header("Origin","https://untrusted.example").POST(HttpRequest.BodyPublishers.noBody()).build(),HttpResponse.BodyHandlers.ofString());assertThat(r.statusCode()).isEqualTo(403);}
}
