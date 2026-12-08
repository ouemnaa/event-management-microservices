import { TestBed } from '@angular/core/testing';
import {
  HttpTestingController,
  provideHttpClientTesting,
} from '@angular/common/http/testing';
import { provideHttpClient } from '@angular/common/http';
import { FeedbackApiService } from './feedback-api.service';
import { API_BASE_URL } from './api-base-url';
import { Feedback, FeedbackAverage } from './models';

const BASE = '/api';

describe('FeedbackApiService', () => {
  let service: FeedbackApiService;
  let httpMock: HttpTestingController;

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        provideHttpClient(),
        provideHttpClientTesting(),
        { provide: API_BASE_URL, useValue: BASE },
        FeedbackApiService,
      ],
    });
    service = TestBed.inject(FeedbackApiService);
    httpMock = TestBed.inject(HttpTestingController);
  });

  afterEach(() => httpMock.verify());

  it('should be created', () => {
    expect(service).toBeTruthy();
  });

  it('getForEvent(id) should call GET /feedback/event/:id', () => {
    const mock: Feedback[] = [];
    service.getForEvent(1).subscribe(r => expect(r).toEqual(mock));
    const req = httpMock.expectOne(`${BASE}/api/v1/feedback/event/1`);
    expect(req.request.method).toBe('GET');
    req.flush(mock);
  });

  it('getAverage(id) should call GET /feedback/event/:id/average', () => {
    const mock: FeedbackAverage = { eventId: 1, averageRating: 4.2, totalFeedbacks: 5 };
    service.getAverage(1).subscribe(r => expect(r).toEqual(mock));
    const req = httpMock.expectOne(`${BASE}/api/v1/feedback/event/1/average`);
    expect(req.request.method).toBe('GET');
    req.flush(mock);
  });

  it('create() should call POST /feedback/:eventId/:participantId', () => {
    service.create(1, 2, { note: 5 }).subscribe();
    const req = httpMock.expectOne(`${BASE}/api/v1/feedback`);
    expect(req.request.method).toBe('POST');
    expect(req.request.body).toEqual({ note: 5, eventId: 1, participantId: 2 });
    req.flush({ id: 99 });
  });

  it('delete(id) should call DELETE /feedback/:id', () => {
    service.delete(7).subscribe();
    const req = httpMock.expectOne(`${BASE}/api/v1/feedback/7`);
    expect(req.request.method).toBe('DELETE');
    req.flush(null);
  });
});
