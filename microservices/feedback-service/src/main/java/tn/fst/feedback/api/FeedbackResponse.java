package tn.fst.feedback.api;
import java.time.Instant;
import tn.fst.feedback.domain.Feedback;
public record FeedbackResponse(long id,int eventId,int participantId,int note,String commentaire,Instant date){
 public static FeedbackResponse from(Feedback value){return new FeedbackResponse(value.id,value.eventId,value.participantId,value.note,value.commentaire,value.date);}
}
