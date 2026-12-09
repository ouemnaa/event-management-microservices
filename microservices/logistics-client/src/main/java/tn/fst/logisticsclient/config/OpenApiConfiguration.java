package tn.fst.logisticsclient.config;
import java.util.Map;
import io.swagger.v3.oas.models.*;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.media.*;
import io.swagger.v3.oas.models.responses.ApiResponse;
import io.swagger.v3.oas.models.security.*;
import org.springdoc.core.customizers.OpenApiCustomizer;
import org.springframework.context.annotation.*;

@Configuration
public class OpenApiConfiguration {
 @Bean OpenAPI businessOpenApi(){return new OpenAPI().info(new Info().title("logistics-client API").version("1.0").description("Real distributed APIs. Basic authentication and CSRF are enforced at API Gateway; direct service access is trusted loopback infrastructure, not an authenticated public boundary. New Event metadata writes use CQRS; CQRS deletion is unsupported."))
  .components(new Components().addSecuritySchemes("gatewayBasic",new SecurityScheme().type(SecurityScheme.Type.HTTP).scheme("basic")))
  .addSecurityItem(new SecurityRequirement().addList("gatewayBasic"));}
 @Bean OpenApiCustomizer documentedErrors(){return api->{
  if(api.getPaths()==null)return;
  api.getPaths().forEach((path,item)->item.readOperationsMap().forEach((method,operation)->{
   if(operation.getSummary()==null)operation.setSummary(method.name()+" "+path);
   String description=path.contains("/cqrs/commands")?"Axon command. Returns 202 COMMITTED_PROJECTION_PENDING; poll the query API until the submitted metadata projects. Do not retry an uncertain write blindly.":
    path.contains("/history")?"Actual immutable Axon events in ascending sequence, starting at zero; at most 1000 entries. Legacy Events have no CQRS history.":
    path.contains("/participants/")?"Register/remove a Participant using numeric IDs. Duplicate registrations conflict; archived Participants cannot register.":
    path.contains("/logistics/")?"Resource assignment is distinct from reservation. A resource can belong to at most one Event. Costs include assigned, reserved, non-archived quantities times unit price.":
    path.contains("feedback")?"Feedback requires a registered Participant and an Event ending strictly before today in Africa/Tunis. Integer rating 1..5; one review per Event/Participant.":
    path.contains("event-stats")?"Composed from real owning services. Global reservation costs include unassigned reserved resources; missing dependencies fail explicitly, without fabricated zero totals.":
    "Business operation using the existing service contract. DELETE on Participants/Logistics archives; CQRS-owned Event deletion is rejected.";
   operation.setDescription(description);
   Map.of("400","Validation or business eligibility rejected","401","Gateway: authentication missing/invalid","403","Gateway: permission or CSRF rejected","404","Identifier not found (or legacy Event has no CQRS identity)","409","Duplicate, ownership or association conflict","429","Dependency request quota exhausted","502","Invalid downstream response","503","Service/database unavailable or circuit open","504","Downstream response timed out")
    .forEach((code,text)->operation.getResponses().addApiResponse(code,new ApiResponse().description(text).content(new Content().addMediaType("application/json",new MediaType().schema(new ObjectSchema().addProperty("message",new StringSchema()).addProperty("code",new StringSchema()).addProperty("status",new IntegerSchema()))))));
   if(path.endsWith("/cqrs/queries/{id}")&&method.name().equals("GET"))operation.getResponses().addApiResponse("202",new ApiResponse().description("NOT_PROJECTED: pending projection or processing error; inspect history and /cqrs/status").content(new Content().addMediaType("application/json",new MediaType().schema(new ObjectSchema().addProperty("idEvent",new IntegerSchema()).addProperty("status",new StringSchema()).addProperty("message",new StringSchema())))));
  }));
 };}
}
