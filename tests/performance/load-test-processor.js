module.exports = {
  beforeRequest: (requestParams) => {
    requestParams.headers = requestParams.headers || {};
    requestParams.headers["Content-Type"] = "application/json";
    return requestParams;
  }
};
