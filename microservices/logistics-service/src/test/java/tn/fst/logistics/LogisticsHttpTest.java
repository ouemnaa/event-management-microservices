package tn.fst.logistics;

import java.net.URI;
import java.net.http.*;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(properties = {"spring.config.name=isolated-test", "spring.config.import=", "spring.cloud.config.enabled=false", "eureka.client.enabled=false",
    "spring.datasource.url=jdbc:h2:mem:http;DB_CLOSE_DELAY=-1", "spring.datasource.driver-class-name=org.h2.Driver",
    "spring.datasource.username=sa", "spring.datasource.password=", "spring.jpa.hibernate.ddl-auto=create-drop"},
    webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class LogisticsHttpTest {
    @LocalServerPort int port;
    @Test void documentsReservationAndValidationContracts() throws Exception {
        var response=call("GET","/v3/api-docs","");
        assertThat(response.statusCode()).isEqualTo(200);
        var schema=new tools.jackson.databind.ObjectMapper().readTree(response.body());
        assertThat(schema.at("/paths/~1logistics~1reserved/get").isMissingNode()).isFalse();
        assertThat(schema.at("/paths/~1logistics/post/responses/400/description").asString()).contains("Validation");
        assertThat(schema.at("/components/securitySchemes/gatewayBasic/scheme").asString()).isEqualTo("basic");
    }
    HttpClient http = HttpClient.newHttpClient();
    HttpResponse<String> call(String method, String path, String json) throws Exception {
        return http.send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+path))
            .header("Content-Type", "application/json").method(method, HttpRequest.BodyPublishers.ofString(json)).build(), HttpResponse.BodyHandlers.ofString());
    }
    @Test void crudAndCosts() throws Exception {
        var created=call("POST", "/logistics", "{\"description\":\"chairs\",\"reserve\":true,\"prixUnit\":2.5,\"quantite\":4}");
        assertThat(created.statusCode()).isEqualTo(201);
        // Isolated empty database uses identity 1.
        assertThat(call("GET","/logistics/1/cout", "").body()).isEqualTo("10.0");
        assertThat(call("GET","/logistics/reserved", "").body()).contains("chairs");
        assertThat(call("PUT","/logistics", "{\"idLog\":1,\"description\":\"tables\",\"reserve\":false,\"prixUnit\":3,\"quantite\":2}").statusCode()).isEqualTo(200);
        assertThat(call("GET","/logistics/1/cout", "").body()).isEqualTo("6.0");
        assertThat(call("DELETE","/logistics/1", "").statusCode()).isEqualTo(204);
        assertThat(call("GET","/logistics/1", "").statusCode()).isEqualTo(404);
    }
    @Test void rejectsInvalidWritesAndMissingUpdates() throws Exception {
        assertThat(call("POST","/logistics", "{\"description\":\"bad\",\"prixUnit\":-1}").statusCode()).isEqualTo(400);
        assertThat(call("PUT","/logistics", "{\"idLog\":999,\"description\":\"missing\"}").statusCode()).isEqualTo(404);
        assertThat(call("GET","/faults/slow", "").statusCode()).isEqualTo(404);
    }
}
