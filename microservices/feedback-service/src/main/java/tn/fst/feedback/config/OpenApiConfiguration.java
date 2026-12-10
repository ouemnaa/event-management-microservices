package tn.fst.feedback.config;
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
 @Bean OpenAPI businessOpenApi(){return new OpenAPI().info(new Info().title("feedback-service API").version("1.0").description("Real distributed APIs. Basic authentication and CSRF are enforced at API Gateway; direct service access is trusted loopback infrastructure, not an authenticated public boundary. New Event metadata writes use CQRS; CQRS deletion is unsupported."))
  .components(new Components().addSecuritySchemes("gatewayBasic",new SecurityScheme().type(SecurityScheme.Type.HTTP).scheme("basic")))
  .addSecurityItem(new SecurityRequirement().addList("gatewayBasic"));}
 @Bean OpenApiCustomizer documentedErrors(){return api->{
  if(api.getPaths()==null)return;
  api.getPaths().forEach((path,item)->item.readOperationsMap().forEach((method,operation)->{
   if(operation.getSummary()==null)operation.setSummary(method.name()+" "+path);
   String description="Feedback requires a registered Participant and an Event ending strictly before today in Africa/Tunis. Integer rating 1..5; one review per Event/Participant. Ratings/counts are computed from stored Feedback.";
   operation.setDescription(description);
   Map.of("400","Validation or business eligibility rejected","401","Gateway: authentication missing/invalid","403","Gateway: permission or CSRF rejected","404","Identifier not found (or legacy Event has no CQRS identity)","409","Duplicate, ownership or association conflict","429","Dependency request quota exhausted","502","Invalid downstream response","503","Service/database unavailable or circuit open","504","Downstream response timed out")
    .forEach((code,text)->operation.getResponses().addApiResponse(code,new ApiResponse().description(text).content(new Content().addMediaType("application/json",new MediaType().schema(new ObjectSchema().addProperty("message",new StringSchema()).addProperty("code",new StringSchema()).addProperty("status",new IntegerSchema()))))));
   if(path.endsWith("/cqrs/queries/{id}")&&method.name().equals("GET"))operation.getResponses().addApiResponse("202",new ApiResponse().description("NOT_PROJECTED: pending projection or processing error; inspect history and /cqrs/status").content(new Content().addMediaType("application/json",new MediaType().schema(new ObjectSchema().addProperty("idEvent",new IntegerSchema()).addProperty("status",new StringSchema()).addProperty("message",new StringSchema())))));
  }));
 };}
}
