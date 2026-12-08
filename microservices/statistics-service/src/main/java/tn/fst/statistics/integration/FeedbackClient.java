package tn.fst.statistics.integration;
import java.util.List;
import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.*;
@FeignClient(name="feedback-service")
public interface FeedbackClient {
 record Summary(Integer eventId,Long totalFeedbacks,Double averageRating){}
 @GetMapping("/api/v1/feedback/summaries") List<Summary> batch(@RequestParam("eventIds") List<Integer> ids);
}
