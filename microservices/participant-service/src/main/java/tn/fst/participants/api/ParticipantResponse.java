package tn.fst.participants.api;
import tn.fst.participants.domain.*;
public record ParticipantResponse(int idPart,String nom,String prenom,Tache tache,boolean active) {
 public static ParticipantResponse from(Participant p){return new ParticipantResponse(p.idPart,p.nom,p.prenom,p.tache,p.active);}
}
