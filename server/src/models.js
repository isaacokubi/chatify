// Mongoose model and authentication composition. Schemas remain behavior-compatible with the API entrypoint.
export function createChatifyModels({
  mongoose,
  PAYMENT_STATUSES,
  createPlatformFeeCollector,
  createAuthMiddleware,
  createHash,
  randomBytes,
  jwt,
  env,
}) {
  const O=mongoose.Schema.Types.ObjectId;
  const platformFeeCollector=createPlatformFeeCollector({mongoose});
  // User accounts include password hashes, profile/privacy settings, blocked users and push-notification tokens.
  const User=mongoose.model('User',new mongoose.Schema({name:{type:String,required:true,trim:true,maxlength:80},email:{type:String,unique:true,lowercase:true,trim:true,required:true},sessionVersion:{type:Number,default:0},phone:String,encryptionPublicKey:{type:String,select:true},passwordHash:{type:String,required:true},emailVerified:{type:Boolean,default:true},emailVerificationTokenHash:String,emailVerificationExpiresAt:Date,profileImage:String,status:{type:String,default:'active'},role:{type:String,enum:['user','admin'],default:'user',index:true},demoSeedKey:{type:String,select:false},lastSeen:Date,privacy:{lastSeen:{type:Boolean,default:true},readReceipts:{type:Boolean,default:true}},blockedUsers:[O],pushTokens:{type:[String],default:[]},notificationPreferences:{messages:{type:Boolean,default:true},mentions:{type:Boolean,default:true},memories:{type:Boolean,default:true}}},{timestamps:true}));
  User.schema.index({name:'text',email:'text'});
  // Conversations track direct/group membership, group admins, hidden state and the latest-message summary.
  const Conversation=mongoose.model('Conversation',new mongoose.Schema({type:{type:String,enum:['direct','group'],default:'direct'},participants:[{type:O,ref:'User'}],hiddenFor:{type:[O],default:[]},directKey:{type:String,unique:true,sparse:true},title:String,description:String,image:String,admins:[O],lastMessage:{text:String,senderId:O,createdAt:Date}},{timestamps:true}));
  Conversation.schema.index({participants:1,updatedAt:-1}); Conversation.schema.index({participants:1,updatedAt:-1,_id:-1},{name:'participant_recent_conversations_v1'});
  // Messages store text/media, replies, reactions, delivery/read receipts and application-level expiry state.
  const Message=mongoose.model('Message',new mongoose.Schema({conversationId:{type:O,index:true},senderId:{type:O,index:true},clientMutationId:{type:String,select:false},text:{type:String,trim:true,maxlength:5000},encryptedPayload:{type:String,select:true},encryptionVersion:{type:Number,enum:[1]},messageType:{type:String,enum:['text','image','file'],default:'text'},mediaUrl:String,replyTo:O,mentions:{type:[O],default:[]},reactions:[{userId:O,emoji:String}],hiddenFor:[O],deliveredTo:[O],readBy:[O],expiryType:{type:String,enum:['NONE','AFTER_READ','AFTER_TIME','AFTER_REPLY'],default:'NONE'},expiresAt:Date,expiredAt:Date,deletedAt:Date},{timestamps:true}));
  Message.schema.index({conversationId:1,createdAt:-1,_id:-1},{name:'conversation_history_cursor_v1'}); Message.schema.index({senderId:1,clientMutationId:1},{unique:true,partialFilterExpression:{clientMutationId:{$type:'string'}},name:'message_sender_mutation_unique_v1'}); Message.schema.index({expiresAt:1,expiredAt:1,conversationId:1},{name:'message_expiry_sweep_v1'});
  // Memory Cards are user-owned structured notes extracted from conversation context or entered by the user.
  const Memory=mongoose.model('Memory',new mongoose.Schema({userId:{type:O,index:true},conversationId:O,personId:{type:O,index:true},personName:{type:String,trim:true,maxlength:80},type:{type:String,enum:['EVENT','PAYMENT','PLACE','TASK','NOTE','OTHER']},title:String,description:String,date:Date,time:String,location:String,sourceMessageId:O,completed:{type:Boolean,default:false}},{timestamps:true}));
  // Supports bounded newest-first user memory reads and cursor pagination without scanning deep offsets.
  Memory.schema.index({userId:1,createdAt:-1,_id:-1},{name:'user_memory_history_cursor_v1'});
  // Persist every message that has already produced a memory suggestion. This ledger is deliberately separate from Memory so deleting a saved card never makes its source message eligible again.
  const MemorySuggestionSeen=mongoose.model('MemorySuggestionSeen',new mongoose.Schema({userId:{type:O,required:true},conversationId:{type:O,required:true},sourceMessageId:{type:O,required:true},status:{type:String,enum:['suggested','saved','dismissed','deleted'],default:'suggested'}},{timestamps:true}));
  MemorySuggestionSeen.schema.index({userId:1,sourceMessageId:1},{unique:true});
  const SavedContact=mongoose.model('SavedContact',new mongoose.Schema({userId:{type:O,required:true,index:true},contactUserId:{type:O,ref:'User',required:true,index:true},nameOverride:{type:String,trim:true,maxlength:80}},{timestamps:true}));
  // Short-lived status updates. MongoDB removes expired Sparks automatically.
  const Spark=mongoose.models.Spark||mongoose.model('Spark',new mongoose.Schema({
    authorId:{type:O,ref:'User',required:true,index:true},
    authorName:{type:String,required:true,trim:true,maxlength:80},
    authorImage:{type:String,default:'',maxlength:2048},
    text:{type:String,default:'',trim:true,maxlength:500},
    mediaType:{type:String,enum:['image','video'],default:undefined},
    mediaUrl:{type:String,default:'',maxlength:12000000},
    viewedBy:{type:[O],ref:'User',default:[]},
    expiresAt:{type:Date,required:true,index:{expires:0}},
  },{timestamps:true}));
  // Feed queries filter by author and expiry while sorting newest-first. This additive
  // compound index keeps contact-based Spark reads bounded as the collection grows.
  Spark.schema.index({authorId:1,createdAt:-1,expiresAt:1},{name:'spark_feed_author_created_expiry_v1'});
  
  SavedContact.schema.index({userId:1,contactUserId:1},{unique:true});
  // Durable idempotent push-notification outbox shared by API replicas.
  const NotificationJob=mongoose.model('NotificationJob',new mongoose.Schema({recipientId:{type:O,required:true},messageId:{type:O,required:true},conversationId:{type:O,required:true},mention:{type:Boolean,default:false},status:{type:String,enum:['queued','processing','done','failed'],default:'queued',index:true},availableAt:{type:Date,default:Date.now,required:true},lockedUntil:Date,attempts:{type:Number,default:0},completedAt:Date,expireAt:Date,lastError:{type:String,maxlength:180}},{timestamps:true,collection:'notificationjobs'}));
  NotificationJob.schema.index({recipientId:1,messageId:1},{unique:true,name:'notification_job_dedupe_v1'});
  NotificationJob.schema.index({status:1,availableAt:1,lockedUntil:1,createdAt:1},{name:'notification_jobs_claim_v1'});
  NotificationJob.schema.index({expireAt:1},{expireAfterSeconds:0,name:'notification_jobs_ttl_v1',partialFilterExpression:{expireAt:{$type:'date'}}});
  const PasswordReset=mongoose.model('PasswordReset',new mongoose.Schema({userId:{type:O,required:true,index:true},tokenHash:{type:String,required:true,unique:true},expiresAt:{type:Date,required:true,expires:0}},{timestamps:true}));
  // Payment records track requester/payer, amount, provider references and lifecycle status.
  const Payment=mongoose.model('Payment',new mongoose.Schema({paymentId:{type:String,required:true,unique:true,index:true},requesterId:{type:O,required:true,index:true},payerId:{type:O,required:true,index:true},conversationId:{type:O,index:true},amount:{type:Number,required:true,min:1,max:150000},currency:{type:String,enum:['KES'],default:'KES'},baseAmount:{type:Number,min:1,max:150000},platformFee:{type:Number,min:0,max:750,default:0},totalAmount:{type:Number,min:1,max:150000},platformFeeRate:{type:Number,default:0},platformFeeStatus:{type:String,enum:['NOT_APPLICABLE','PENDING_PAYMENT','PENDING_SETTLEMENT','SETTLED','FAILED'],default:'NOT_APPLICABLE'},feeCollectionMode:{type:String,enum:['combined','separate'],default:'separate'},billingType:{type:String,enum:['workspace_setup','workspace_subscription']},billingWorkspaceType:{type:String,enum:['business','school']},billingWorkspaceId:{type:O,index:true},billingAppliedAt:Date,recipientPhone:{type:String},payerPhone:{type:String},phone:{type:String},businessOrganizationId:{type:O,index:true},businessDocumentId:{type:O,index:true},description:{type:String,required:true,maxlength:80},purpose:{type:String,enum:['REQUEST','SELF_STK'],default:'REQUEST'},status:{type:String,enum:PAYMENT_STATUSES,default:'PENDING',index:true},provider:{type:String,required:true},providerShortcode:String,checkoutRequestId:{type:String,sparse:true,index:true},merchantRequestId:String,providerReceipt:{type:String,default:undefined},resultCode:Number,resultDescription:String,initiationState:{type:String,enum:['NOT_STARTED','IN_PROGRESS','ACCEPTED_PENDING','RETRYABLE_FAILURE','REQUIRES_REVIEW','RESOLVED_PROVIDER','RESOLVED_MANUAL'],default:'NOT_STARTED'},initiatedBy:O,initiatingAt:Date,initiationHistory:{type:[mongoose.Schema.Types.Mixed],default:[]},initiationUncertainAt:Date,confirmationSource:{type:String,enum:['provider_callback','manual_review']},manuallyReviewedBy:O,manuallyReviewedAt:Date,manualReviewEvidenceId:{type:String,select:false},manualReviewReason:{type:String,select:false},reviewHistory:{type:[mongoose.Schema.Types.Mixed],default:[],select:false},reconciliationAttempts:{type:Number,default:0},reconciliationClaimedAt:Date,nextReconciliationAt:Date,reconciliationHistory:{type:[mongoose.Schema.Types.Mixed],default:[]},requestedAt:{type:Date,required:true},initiating:{type:Boolean,default:false},initiatedAt:Date,completedAt:Date,callbackProcessedAt:Date,dismissedBy:{type:[O],default:[]}},{timestamps:true}));
  Payment.schema.add({providerEndpoint:{type:String,enum:['mock','https://sandbox.safaricom.co.ke','https://api.safaricom.co.ke']}});
  Payment.schema.index({checkoutRequestId:1,merchantRequestId:1},{unique:true,sparse:true});
  Payment.schema.index({providerReceipt:1},{unique:true,sparse:true,name:'payment_provider_receipt_unique_v1'});
  // At most one unfinished workspace billing checkout may exist for a workspace/type at a time.
  Payment.schema.index({requesterId:1,billingWorkspaceType:1,billingWorkspaceId:1,billingType:1},{unique:true,name:'workspace_billing_pending_unique_v1',partialFilterExpression:{status:'PENDING',billingWorkspaceId:{$type:'objectId'},billingType:{$type:'string'}}});
  const PlatformFeeLedger=mongoose.models.PlatformFeeLedger||mongoose.model('PlatformFeeLedger',new mongoose.Schema({paymentId:{type:String,required:true,unique:true,index:true},source:{type:String,enum:['personal_request','business_checkout','business_pos','school_fee'],required:true},businessOrganizationId:{type:O,index:true},baseAmount:{type:Number,required:true,min:1},feeAmount:{type:Number,required:true,min:1},totalAmount:{type:Number,required:true,min:1},currency:{type:String,default:'KES'},status:{type:String,enum:['PENDING_SETTLEMENT','SETTLED','REVERSED'],default:'PENDING_SETTLEMENT',index:true},providerReceipt:{type:String,default:null},confirmedAt:{type:Date,required:true}},{timestamps:true}));
  async function recordPlatformFee(payment,source='personal_request',providerReceipt=null){if(!payment||!payment.platformFee||payment.platformFeeStatus==='NOT_APPLICABLE')return;await Payment.updateOne({paymentId:payment.paymentId,status:'SUCCESS'},{$set:{platformFeeStatus:'PENDING_SETTLEMENT'}});await PlatformFeeLedger.updateOne({paymentId:payment.paymentId},{$setOnInsert:{paymentId:payment.paymentId,source,businessOrganizationId:payment.businessOrganizationId||undefined,baseAmount:payment.baseAmount??payment.amount,feeAmount:payment.platformFee,totalAmount:payment.totalAmount??payment.amount,currency:'KES',status:'PENDING_SETTLEMENT',providerReceipt,confirmedAt:payment.completedAt||new Date()}},{upsert:true});}
  const safe=u=>({id:String(u._id),name:u.name,email:u.email,emailVerified:u.emailVerified!==false,phone:u.phone,encryptionPublicKey:u.encryptionPublicKey,profileImage:u.profileImage,status:u.status,role:u.role||'user',lastSeen:u.lastSeen,privacy:u.privacy,notificationPreferences:u.notificationPreferences});
  const visibleUser=u=>{const value=u.toObject?u.toObject():{...u};if(value.privacy?.lastSeen===false)delete value.lastSeen;return value;};
  const RevokedSession=mongoose.models.RevokedSession||mongoose.model('RevokedSession',new mongoose.Schema({
    tokenHash:{type:String,required:true,unique:true},
    expiresAt:{type:Date,required:true},
  },{timestamps:true}));
  RevokedSession.schema.index({expiresAt:1},{expireAfterSeconds:0,name:'revoked_session_expiry_v1'});
  const hashSessionToken=token=>createHash('sha256').update(String(token)).digest('hex');
  const sign=u=>jwt.sign({sub:String(u._id),sv:Number(u.sessionVersion||0),jti:randomBytes(16).toString('hex')},env.jwt,{expiresIn:env.jwtExpiresIn});
  // Authentication middleware verifies a bearer token and loads its user before protected handlers run.
  const auth=createAuthMiddleware({verifyToken:token=>jwt.verify(token,env.jwt),findUser:id=>User.findById(id),isRevoked:token=>RevokedSession.exists({tokenHash:hashSessionToken(token)})});

  return { O, platformFeeCollector, User, Conversation, Message, Memory, MemorySuggestionSeen, SavedContact, Spark, NotificationJob, PasswordReset, Payment, PlatformFeeLedger, recordPlatformFee, safe, visibleUser, RevokedSession, hashSessionToken, sign, auth };
}
