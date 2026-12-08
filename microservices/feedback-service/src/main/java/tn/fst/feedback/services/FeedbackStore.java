package tn.fst.feedback.services;
import java.util.*;
import java.time.Instant;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.feedback.persistence.FeedbackRepository;
import tn.fst.feedback.domain.Feedback;
import tn.fst.feedback.api.FeedbackResponse;
@Service @Transactional(readOnly=true)
public class FeedbackStore {
 private final FeedbackRepository repository;
 public FeedbackStore(FeedbackRepository repository){this.repository=repository;}
 @Transactional public FeedbackResponse create(int event,int participant,int note,String comment,Instant date){return FeedbackResponse.from(repository.saveAndFlush(new Feedback(event,participant,note,comment,date)));}
 public List<FeedbackResponse> list(int event){return repository.findByEventIdOrderByDateAscIdAsc(event).stream().map(FeedbackResponse::from).toList();}
 public record Summary(int eventId,long totalFeedbacks,double averageRating){}
 public List<Summary> summaries(List<Integer> ids){
  if(ids.isEmpty()||ids.size()>100)throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"Provide 1-100 event IDs");
  var values=repository.findByEventIdIn(ids);return ids.stream().distinct().map(id->{var ratings=values.stream().filter(x->x.eventId.equals(id)).mapToInt(x->x.note).summaryStatistics();return new Summary(id,ratings.getCount(),ratings.getCount()==0?0:ratings.getAverage());}).toList();
 }
 @Transactional public void delete(long id){var value=repository.findById(id).orElseThrow(()->new ResponseStatusException(HttpStatus.NOT_FOUND,"Feedback not found"));repository.delete(value);}
}
